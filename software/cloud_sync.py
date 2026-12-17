"""Optional MQTT to Firestore gateway. Run on the trusted laptop."""
import hashlib
import argparse
import json
import os
import queue
import re
import sqlite3
import time
from datetime import datetime, timezone
from pathlib import Path

import firebase_admin
from firebase_admin import firestore
import paho.mqtt.client as mqtt
from dotenv import load_dotenv

load_dotenv(Path(__file__).parent / ".env")
DEVICE = os.getenv("DEVICE_ID", "cabinet01")
TOPIC = f"medcab/{DEVICE}"


def utc(ts=None):
    if isinstance(ts, (int, float)) and 0 < ts < 4102444800:
        return datetime.fromtimestamp(ts, timezone.utc)
    return datetime.now(timezone.utc)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--monitor-only', action='store_true', help='Mirror laptop schedule without publishing MQTT commands')
    parser.add_argument('--family', action='store_true')
    args = parser.parse_args()
    if args.family:
        from family import process, notify
        from concurrent.futures import ThreadPoolExecutor
        pool = ThreadPoolExecutor(max_workers=1)
        if args.monitor_only:
            parser.error('Choose one gateway mode')
    last_schedule = None
    schedule_path = Path(__file__).parent / 'data' / 'schedule.json'
    if not os.getenv("GOOGLE_APPLICATION_CREDENTIALS"):
        raise SystemExit("Set GOOGLE_APPLICATION_CREDENTIALS to your service account JSON path.")
    firebase_admin.initialize_app()
    db = firestore.client()
    cabinet = db.collection("cabinets").document(DEVICE)
    if args.family and DEVICE != 'cabinet01':
        if not re.fullmatch('[A-Za-z0-9_-]+', DEVICE):
            raise ValueError('Invalid device ID')
        schedule_path = schedule_path.with_name(f'schedule_{DEVICE}.json')
    incoming = queue.Queue()
    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
    client.username_pw_set(os.getenv("MQTT_USER", "medcab"), os.getenv("MQTT_PASS", ""))
    client.reconnect_delay_set(1, 30)
    client.will_set(f"{TOPIC}/gateway/status", '{"online":false}', qos=1, retain=True)

    def connected(c, userdata, flags, reason, properties):
        print("MQTT:", reason)
        if not reason.is_failure:
            c.subscribe(f"{TOPIC}/#", qos=1)
            c.publish(f"{TOPIC}/gateway/status", '{"online":true}', qos=1, retain=True)

    def received(c, userdata, msg):
        try:
            data = json.loads(msg.payload.decode())
            if isinstance(data, dict):
                incoming.put((msg.topic[len(TOPIC)+1:], data, msg.retain))
        except (ValueError, UnicodeDecodeError):
            print("Invalid JSON:", msg.topic)

    client.on_connect = connected
    client.on_message = received
    client.connect_async(os.getenv("MQTT_HOST", "localhost"), int(os.getenv("MQTT_PORT", "1883")), 30)
    client.loop_start()
    due = {}
    (Path(__file__).parent / "data").mkdir(parents=True, exist_ok=True)
    spool = sqlite3.connect(Path(__file__).parent / "data" / ("cloud_outbox.sqlite3" if DEVICE == "cabinet01" else f"cloud_outbox_{DEVICE}.sqlite3"))
    spool.execute("CREATE TABLE IF NOT EXISTS outbox (id INTEGER PRIMARY KEY, kind TEXT, payload TEXT)")
    spool.execute("CREATE TABLE IF NOT EXISTS alerts (key TEXT PRIMARY KEY)")
    spool.commit()
    spool.execute("CREATE TABLE IF NOT EXISTS due_cache (event_id TEXT PRIMARY KEY, payload TEXT)")
    last_command_check = 0
    last_online = None
    print("Cloud sync running for", DEVICE)
    try:
        while True:
            try:
                kind, data, retained = incoming.get(timeout=1)
                if kind in ("ack/schedule", "status", "gateway/status", "due", "event", "auth", "vitals"):
                    spool.execute("INSERT INTO outbox(kind,payload) VALUES (?,?)",
                                  (kind, json.dumps([data, retained], ensure_ascii=False)))
                    spool.commit()
            except queue.Empty:
                pass
            # Keep failed writes on disk and retry in arrival order.
            try:
                for row_id, kind, payload in spool.execute(
                        "SELECT id,kind,payload FROM outbox ORDER BY id LIMIT 100").fetchall():
                    data, retained = json.loads(payload)
                    alert = None
                    if kind == 'ack/schedule' and not retained and type(data.get('version')) is int and type(data.get('applied')) is bool:
                        ref = cabinet.collection('requests').document('schedule')
                        snap=ref.get()
                        req=snap.to_dict() or {}
                        if req.get('state')=='published' and req.get('version')==data['version']:
                            ref.update({'acknowledged':data['applied'],'state':'published' if data['applied'] else 'rejected','ackTime':utc()},option=db.write_option(last_update_time=snap.update_time))
                    elif kind == "status" and isinstance(data.get("online"),bool):
                        if args.family and not retained and data["online"] is False and last_online is not False:
                            alert = ("offline:" + str(row_id) + ":" + str(time.time()), "Tủ mất kết nối")
                        if not retained:
                            if last_online != data['online']:
                                cabinet.collection('events').add({'type':'online' if data['online'] else 'offline','time':utc(data.get('ts'))})
                            cabinet.set({'online':data['online'],'statusTime':utc(data.get('ts'))},merge=True)
                        elif data['online'] is False:
                            cabinet.set({'online':False},merge=True)
                        last_online = data["online"]
                    elif kind == "gateway/status" and data.get("online") is False and not retained:
                        cabinet.set({"online": False, "statusTime": utc()}, merge=True)
                    elif kind == "due":
                        if data.get("event_id"):
                            eid=str(data['event_id'])
                            spool.execute('INSERT OR REPLACE INTO due_cache VALUES (?,?)',(eid,json.dumps(data)))
                            if data.get('slot') and data.get('due_ts'):
                                cabinet.collection('events').document(hashlib.sha256((eid+':due').encode()).hexdigest()).set({'eventId':eid,'type':'due','time':utc(data['due_ts']),'dueTime':utc(data['due_ts']),'slot':data['slot'],'med':data.get('med','')})
                    elif kind in ("event", "auth") and data.get("event_id"):
                        event_id = str(data["event_id"])
                        cached=spool.execute('SELECT payload FROM due_cache WHERE event_id=?',(event_id,)).fetchone()
                        info=json.loads(cached[0]) if cached else {}
                        due_ts=info.get('due_ts',data.get('due_ts'))
                        event_type = data.get("type") if kind == "event" else "auth_" + str(data.get("result", "unknown"))
                        if isinstance(event_type, str):
                            key = hashlib.sha256((event_id + ":" + event_type).encode()).hexdigest()
                            if args.family and not retained and event_type in ("missed","button_override","auth_timeout"):
                                alert = (key, {"missed":"Bỏ lỡ lịch thuốc","button_override":"Đã dùng nút dự phòng","auth_timeout":"Hết giờ xác thực"}[event_type])
                            cabinet.collection("events").document(key).set({
                                "eventId": event_id, "type": event_type, "time": utc(data.get("ts")),
                                "dueTime":utc(due_ts) if type(due_ts) in (int,float) and 0<due_ts<4102444800 else None,
                                "method":str(data.get("method","")),
                                "slot": info.get("slot", data.get("slot", "")),
                                "med": info.get("med", data.get("med", "")),
                            }, merge=True)
                    elif kind == "vitals":
                        hr, spo2 = data.get("hr"), data.get("spo2")
                        valid = (data.get("valid") is True and isinstance(hr, (float, int))
                                 and isinstance(spo2, (float, int)) and 30 <= hr <= 220 and 50 <= spo2 <= 100)
                        key = hashlib.sha256(json.dumps(data, sort_keys=True).encode()).hexdigest()
                        cabinet.collection("vitals").document(key).set({
                            "time": utc(data.get("ts")), "hr": hr if valid else None,
                            "spo2": spo2 if valid else None, "valid": valid})
                    if alert and spool.execute("INSERT OR IGNORE INTO alerts VALUES (?)",(alert[0],)).rowcount:
                        pool.submit(notify,db,DEVICE,alert[1])
                    spool.execute("DELETE FROM outbox WHERE id=?", (row_id,))
                    spool.commit()
            except Exception as exc:
                print("Cloud write failed:", type(exc).__name__)
                time.sleep(5)
            if args.family:
                if time.monotonic()-last_command_check >= 8 and client.is_connected():
                    last_command_check=time.monotonic()
                    try:
                        process(db,cabinet,client,TOPIC,schedule_path)
                        if DEVICE == 'cabinet01':
                            process(db,db.document('cabinets/demo02'),None,None,None)
                    except Exception as exc:
                        print("Schedule failed:",type(exc).__name__)
                continue
            if args.monitor_only:
                if time.monotonic() - last_command_check >= 5 and schedule_path.exists():
                    last_command_check = time.monotonic()
                    try:
                        raw = schedule_path.read_text(encoding='utf-8-sig')
                        if raw != last_schedule:
                            items = json.loads(raw)['items']
                            if not isinstance(items, list):
                                raise ValueError('Invalid schedule')
                            cabinet.set({'items': items}, merge=True)
                            last_schedule = raw
                            print('Schedule synced:', DEVICE)
                    except Exception as exc:
                        print('Schedule sync failed:', type(exc).__name__)
                continue
            if time.monotonic() - last_command_check >= 5 and client.is_connected():
                last_command_check = time.monotonic()
                try:
                    commands = cabinet.collection("commands").where("state", "==", "pending").stream()
                    for command in commands:
                        data = command.to_dict()
                        result = client.publish(f"{TOPIC}/cmd/schedule", json.dumps({
                            "version": data["version"], "items": data["items"]}), qos=1, retain=True)
                        result.wait_for_publish(timeout=5)
                        if result.is_published():
                            command.reference.update({"state": "published"})
                except Exception as exc:
                    print("Command sync failed:", type(exc).__name__)
    except KeyboardInterrupt:
        pass
    finally:
        if client.is_connected():
            result = client.publish(f"{TOPIC}/gateway/status", '{"online":false}', qos=1, retain=True)
            result.wait_for_publish(timeout=2)
        client.loop_stop()
        client.disconnect()
        spool.close()


if __name__ == "__main__":
    main()

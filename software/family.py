import os
from runtime_config import LOCAL_KEYS
import json
import unicodedata
import re
import time
from pathlib import Path
from urllib.parse import urlparse
from pywebpush import webpush
from firebase_admin import firestore

KEY = Path(os.getenv('VAPID_PRIVATE_KEY') or LOCAL_KEYS/'webpush.pem')


def lcd_name(text):
    return unicodedata.normalize('NFD', text.replace('Đ','D').replace('đ','d')).encode('ascii','ignore').decode().strip()


def validate(items):
    if not isinstance(items, list) or not 1 <= len(items) <= 3:
        return False
    slots, used = set(), set()
    for row in items:
        if not isinstance(row, dict) or set(row) - {"enabled"} != {"slot","med","time","days"}:
            return False
        if not isinstance(row.get("enabled",True),bool) or not all(isinstance(row[k],str) for k in ("slot","med","time","days")):
            return False
        slot, med, hour, days = (row[k] for k in ("slot","med","time","days"))
        if not (re.fullmatch("[A-Za-z0-9_]{1,20}", slot) and slot not in slots
                and len(med)<=40 and med.isprintable() and re.fullmatch("[ -~]{1,40}", lcd_name(med))
                and re.fullmatch("([01][0-9]|2[0-3]):[0-5][0-9]", hour)
                and re.fullmatch("[1-7]{1,7}",days)):
            return False
        slots.add(slot)
        if not row.get("enabled",True):
            continue
        for day in days:
            if (day,hour) in used:
                return False
            used.add((day,hour))
    return bool(used)


def member(user, device):
    return user.get("cabinetId")==device or device in user.get("cabinetIds",[])


def notify(db, device, text):
    from google.cloud.firestore_v1.base_query import FieldFilter
    users=db.collection("users")
    ids={u.id for field,op in [("cabinetId","=="),("cabinetIds","array_contains")]
         for u in users.where(filter=FieldFilter(field,op,device)).stream()}
    for uid in ids:
        try:
            snap=db.collection("subscriptions").document(uid).get()
            if not snap.exists:
                continue
            sub=json.loads(snap.get("subscription"))
            url=urlparse(sub["endpoint"])
            if url.scheme!="https" or url.netloc!="web.push.apple.com":
                continue
            webpush(subscription_info=sub,data=device+" · "+text,vapid_private_key=str(KEY),
                    vapid_claims={"sub":os.getenv('VAPID_SUBJECT') or f'https://{db.project}.web.app'},timeout=8,ttl=600)
        except Exception as exc:
            print("Push failed:",type(exc).__name__)


def process(db, cabinet, client, topic, path):
    ref=cabinet.collection("requests").document("schedule")
    req=ref.get().to_dict() or {}
    if req.get("state")!="pending":
        return
    user=db.collection("users").document(req["uid"]).get().to_dict() or {}
    current=cabinet.get().to_dict() or {}
    items=req["items"]
    if (not member(user,cabinet.id) or cabinet.id not in user.get("editableCabinetIds",[]) or not validate(items)
            or req["base"]!=current.get("scheduleVersion",0)
            or time.time()-req["sent"].timestamp()>900):
        ref.update({"state":"rejected"})
        return
    version=max(int(req["sent"].timestamp()),req["base"]+1)
    if current.get("simulation") or cabinet.id == "demo02":
        batch=db.batch()
        batch.update(cabinet,{"items":items,"scheduleVersion":version})
        batch.update(ref,{"state":"simulated","version":version})
        batch.commit()
        return
    wire=[dict(slot=d["slot"],time=d["time"],days=d["days"],med=lcd_name(d["med"])) for d in items if d.get("enabled", True)]
    payload=json.dumps({"version":version,"items":wire})
    ack=client.publish(topic+"/cmd/schedule",payload,qos=1,retain=True)
    ack.wait_for_publish(timeout=5)
    if not ack.is_published():
        return
    tmp=path.with_suffix(".pending")
    tmp.write_text(payload,encoding="utf8")
    tmp.replace(path)
    batch=db.batch()
    batch.set(cabinet,{"items":items,"scheduleVersion":version},merge=True)
    batch.update(ref,{"state":"published","version":version})
    batch.commit()

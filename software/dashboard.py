import hmac
import json
import os
import time
from datetime import datetime, time as dtime, timedelta
from html import escape
from pathlib import Path

import pandas as pd
import streamlit as st
from paho.mqtt import publish

# Dùng lại cấu hình và ngưỡng từ bridge.py
from bridge import (EVENTS_CSV, VITALS_CSV, HR_LOW, HR_HIGH, SPO2_LOW, TOPIC,
                    MQTT_HOST, MQTT_PORT, MQTT_USER, MQTT_PASS, VN_TZ)

BASE = Path(__file__).parent
SCHEDULE_JSON = BASE / "data" / "schedule.json"
DASH_PASS = os.getenv("DASH_PASS", "")

MAX_ITEMS = 3     # tủ có 3 ngăn thuốc
DAY_OPTIONS = {1: "T2", 2: "T3", 3: "T4", 4: "T5", 5: "T6", 6: "T7", 7: "CN"}
DEFAULT_SCHEDULE = [
    {"slot": "sang", "time": "08:00", "days": "1234567", "med": "Thuoc A"},
    {"slot": "trua", "time": "12:00", "days": "1234567", "med": "Thuoc B"},
    {"slot": "toi", "time": "20:00", "days": "1234567", "med": "Thuoc C"},
]

# (biểu tượng, nội dung, mức độ)
EVENT_INFO = {
    ("due", "due"): ("⏰", "Đến giờ uống thuốc", "idle"),
    ("event", "dispensed"): ("✅", "Đã cấp thuốc", "ok"),
    ("event", "missed"): ("⚠️", "Bỏ lỡ liều", "bad"),
    ("event", "auth_timeout"): ("🔒", "Hết thời gian xác thực", "warn"),
    ("event", "button_override"): ("🔘", "Lấy bằng nút dự phòng", "warn"),
    ("auth", "ok"): ("🙂", "Xác thực khuôn mặt đạt", "ok"),
    ("auth", "fail"): ("🚫", "Xác thực khuôn mặt không đạt", "warn"),
    ("status", "online"): ("📶", "Tủ kết nối", "ok"),
    ("status", "offline"): ("📵", "Tủ mất kết nối", "bad"),
}

CSS = """<style>
header[data-testid="stHeader"], #MainMenu, footer {display: none !important;}
.block-container {max-width: 760px; padding: 1.4rem 1rem 3rem;}
html, body, [class*="css"] {font-family: -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;}
.app-title {font-size: 1.55rem; font-weight: 700; color: #0F172A; line-height: 1.2;}
.muted {color: #64748B; font-size: 0.85rem;}
.section {font-size: 1.05rem; font-weight: 700; color: #0F172A; margin: 1.6rem 0 0.6rem;}
.status {display: flex; align-items: center; gap: 12px; padding: 14px 16px; border-radius: 14px; border: 1px solid #E2E8F0; background: #FFFFFF; margin-top: 0.9rem;}
.status .dot {width: 12px; height: 12px; border-radius: 50%; flex: none; background: #94A3B8;}
.status.ok .dot {background: #16A34A; box-shadow: 0 0 0 4px #DCFCE7;}
.status.bad .dot {background: #DC2626; box-shadow: 0 0 0 4px #FEE2E2;}
.hero {background: linear-gradient(135deg, #0F766E, #0E7490); color: #FFFFFF; border-radius: 16px; padding: 18px 20px; margin-top: 0.9rem;}
.hero .label {font-size: 0.8rem; opacity: 0.85;}
.hero .big {font-size: 2rem; font-weight: 700; line-height: 1.15;}
.hero .sub {font-size: 0.95rem; opacity: 0.95;}
.grid2 {display: grid; grid-template-columns: 1fr 1fr; gap: 12px;}
.card {background: #FFFFFF; border: 1px solid #E2E8F0; border-radius: 14px; padding: 14px 16px;}
.card .label {font-size: 0.8rem; color: #64748B;}
.card .value {font-size: 1.9rem; font-weight: 700; color: #0F172A; line-height: 1.2;}
.card .value.bad {color: #B91C1C;}
.card .sub {font-size: 0.8rem; color: #64748B;}
.slot {display: flex; align-items: center; gap: 14px; padding: 12px 14px; background: #FFFFFF; border: 1px solid #E2E8F0; border-radius: 12px; margin-bottom: 8px;}
.slot-time {font-size: 1.15rem; font-weight: 700; color: #0F172A; min-width: 3.4rem;}
.slot-main {flex: 1; min-width: 0;}
.slot-main b {color: #0F172A;}
.badge {display: inline-block; padding: 3px 10px; border-radius: 999px; font-size: 0.78rem; font-weight: 600; white-space: nowrap;}
.badge.ok {background: #DCFCE7; color: #166534;}
.badge.bad {background: #FEE2E2; color: #991B1B;}
.badge.warn {background: #FEF3C7; color: #92400E;}
.badge.idle {background: #E2E8F0; color: #475569;}
.log-row {display: flex; justify-content: space-between; gap: 12px; padding: 10px 2px; border-bottom: 1px solid #E8EEF4;}
.log-row .t {color: #64748B; font-size: 0.8rem; white-space: nowrap;}
</style>"""

st.set_page_config(page_title="Tủ thuốc thông minh", page_icon="💊",
                   layout="centered", initial_sidebar_state="collapsed")


# ---------- Tiện ích ----------
def h(x):
    """Escape mọi nội dung động trước khi đưa vào HTML (dữ liệu đến từ MQTT)."""
    return escape(str(x))


def section(title):
    st.markdown(f'<div class="section">{h(title)}</div>', unsafe_allow_html=True)


def card(label, value, sub="", tone=""):
    return (f'<div class="card"><div class="label">{h(label)}</div>'
            f'<div class="value {tone}">{h(value)}</div><div class="sub">{h(sub)}</div></div>')


def check_password():
    if not DASH_PASS or st.session_state.get("auth_ok"):
        return
    st.markdown('<div class="app-title">Tủ thuốc thông minh</div>', unsafe_allow_html=True)
    pw = st.text_input("Mật khẩu", type="password")
    if pw:
        if hmac.compare_digest(pw.encode(), DASH_PASS.encode()):
            st.session_state["auth_ok"] = True
            st.rerun()
        else:
            st.error("Sai mật khẩu")
    st.stop()


def load_csv(path):
    if not path.exists():
        return pd.DataFrame()
    try:
        df = pd.read_csv(path, encoding="utf-8-sig", dtype=str, keep_default_na=False)
    except (PermissionError, pd.errors.EmptyDataError, pd.errors.ParserError, UnicodeDecodeError):
        return pd.DataFrame()
    if "time" not in df.columns:
        return pd.DataFrame()
    df["time"] = pd.to_datetime(df["time"], errors="coerce", utc=True).dt.tz_convert(VN_TZ)
    return df.dropna(subset=["time"]).reset_index(drop=True)


def when(dt, now):
    d = dt.date()
    if d == now.date():
        return f"Hôm nay {dt:%H:%M}"
    if d == (now - timedelta(days=1)).date():
        return f"Hôm qua {dt:%H:%M}"
    return f"{dt:%d/%m} {dt:%H:%M}"


def remaining(delta):
    minutes = int(delta.total_seconds() // 60)
    if minutes < 60:
        return f"còn {max(minutes, 1)} phút"
    hours, mins = divmod(minutes, 60)
    return f"còn {hours} giờ {mins} phút" if mins else f"còn {hours} giờ"


def load_schedule():
    if SCHEDULE_JSON.exists():
        try:
            items = json.loads(SCHEDULE_JSON.read_text(encoding="utf-8"))["items"]
            if isinstance(items, list) and items:
                return items
        except (ValueError, KeyError, OSError):
            pass
    return DEFAULT_SCHEDULE


def next_dose(items, now):
    best = None
    for it in items:
        if not it.get("enabled", True):
            continue
        try:
            hh, mm = map(int, str(it["time"]).split(":"))
        except (KeyError, ValueError):
            continue
        days = str(it.get("days", "1234567"))
        for add in range(8):
            d = (now + timedelta(days=add)).date()
            if str(d.isoweekday()) not in days:     # 1 = Thứ Hai ... 7 = Chủ Nhật
                continue
            dt = datetime(d.year, d.month, d.day, hh, mm, tzinfo=VN_TZ)
            if dt > now:
                if best is None or dt < best[0]:
                    best = (dt, it)
                break
    return best


def dose_status(ev, it, due_dt, now):
    """Trạng thái của một liều trong ngày: (nhãn, mức độ)."""
    if not ev.empty:
        slot = str(it.get("slot", ""))
        dues = ev[(ev["kind"] == "due") & (ev["slot"] == slot) & (ev["time"].dt.date == now.date())]
        if not dues.empty:
            last_due = dues.iloc[-1]
            out = ev[(ev["kind"] == "event") & (ev["event_id"] == last_due["event_id"])
                     & ev["type"].isin(["dispensed", "missed"])]
            if out.empty:
                if now - last_due["time"] < timedelta(minutes=30):
                    return "Đang chờ xác nhận", "warn"
                return "Chưa ghi nhận", "idle"
            last = out.iloc[-1]
            if last["type"] == "dispensed":
                return f"Đã lấy thuốc {last['time']:%H:%M}", "ok"
            return "Bỏ lỡ", "bad"
    return ("Sắp tới", "idle") if due_dt > now else ("Chưa ghi nhận", "idle")


# ---------- Tab theo dõi ----------
@st.fragment(run_every=5)
def live_view():
    ev, vit = load_csv(EVENTS_CSV), load_csv(VITALS_CSV)
    now = datetime.now(VN_TZ)
    schedule = load_schedule()

    # 1. Trạng thái tủ
    tone, title, sub = "idle", "Chưa nhận được dữ liệu từ tủ", ""
    if not ev.empty:
        dev = ev[ev["kind"] == "status"]
        if not dev.empty:
            last = dev.iloc[-1]
            tone, title = ("ok", "Tủ đang trực tuyến") if last["type"] == "online" \
                else ("bad", "Tủ đang ngoại tuyến")
            sub = f"Cập nhật {when(last['time'], now)}"
    st.markdown(f'<div class="status {tone}"><span class="dot"></span><div><b>{h(title)}</b>'
                f'<div class="muted">{h(sub)}</div></div></div>', unsafe_allow_html=True)

    # 2. Liều tiếp theo
    nd = next_dose(schedule, now)
    if nd:
        dt, it = nd
        if dt.date() == now.date():
            day = "hôm nay"
        elif dt.date() == (now + timedelta(days=1)).date():
            day = "ngày mai"
        else:
            day = f"{dt:%d/%m}"
        hero = (f'<div class="hero"><div class="label">Liều tiếp theo</div>'
                f'<div class="big">{dt:%H:%M} · {h(day)}</div>'
                f'<div class="sub">{h(it.get("med") or it.get("slot", ""))} · {h(remaining(dt - now))}</div></div>')
    else:
        hero = ('<div class="hero"><div class="label">Liều tiếp theo</div>'
                '<div class="big">Chưa có lịch</div>'
                '<div class="sub">Vào tab "Lịch uống thuốc" để thêm lịch.</div></div>')
    st.markdown(hero, unsafe_allow_html=True)

    # 3. Các liều hôm nay
    section("Hôm nay")
    today_items = sorted((it for it in schedule
                          if it.get("enabled", True)
                          and str(now.isoweekday()) in str(it.get("days", "1234567"))),
                         key=lambda it: str(it.get("time", "")))
    rows = []
    for it in today_items:
        try:
            hh, mm = map(int, str(it["time"]).split(":"))
        except (KeyError, ValueError):
            continue
        due_dt = now.replace(hour=hh, minute=mm, second=0, microsecond=0)
        label, tone = dose_status(ev, it, due_dt, now)
        rows.append(f'<div class="slot"><div class="slot-time">{h(it["time"])}</div>'
                    f'<div class="slot-main"><b>{h(it.get("med") or it.get("slot", ""))}</b>'
                    f'<div class="muted">Buổi {h(it.get("slot", ""))}</div></div>'
                    f'<span class="badge {tone}">{h(label)}</span></div>')
    if rows:
        st.markdown("".join(rows), unsafe_allow_html=True)
    else:
        st.markdown('<div class="muted">Hôm nay không có lịch uống thuốc.</div>', unsafe_allow_html=True)

    # 4. Chỉ số sinh hiệu
    section("Chỉ số sinh hiệu")
    valid = pd.DataFrame()
    if not vit.empty and {"hr", "spo2", "valid"} <= set(vit.columns):
        vit["hr"] = pd.to_numeric(vit["hr"], errors="coerce")
        vit["spo2"] = pd.to_numeric(vit["spo2"], errors="coerce")
        valid = vit[vit["valid"].str.lower() == "true"].dropna(subset=["hr", "spo2"])
        valid = valid[valid["hr"].between(30, 220) & valid["spo2"].between(50, 100)]
    if valid.empty:
        st.markdown('<div class="muted">Chưa có số đo hợp lệ.</div>', unsafe_allow_html=True)
    else:
        last = valid.iloc[-1]
        hr, spo2 = int(last["hr"]), int(last["spo2"])
        hr_bad = hr < HR_LOW or hr > HR_HIGH
        spo2_bad = spo2 < SPO2_LOW
        st.markdown('<div class="grid2">'
                    + card("Nhịp tim", str(hr), "bpm · " + ("ngoài ngưỡng" if hr_bad else "bình thường"),
                           "bad" if hr_bad else "")
                    + card("SpO₂", f"{spo2}%", "ngoài ngưỡng" if spo2_bad else "bình thường",
                           "bad" if spo2_bad else "")
                    + '</div>', unsafe_allow_html=True)
        st.markdown(f'<div class="muted" style="margin-top:0.5rem">Đo lúc {h(when(last["time"], now))}. '
                    'Đây chỉ là số đo tham khảo từ cảm biến, không phải chẩn đoán y tế.</div>',
                    unsafe_allow_html=True)
        recent = valid[valid["time"] >= now - timedelta(hours=24)]
        if len(recent) > 1:
            with st.expander("Xem biểu đồ 24 giờ qua"):
                st.caption("Nhịp tim (bpm)")
                st.line_chart(recent.set_index("time")["hr"], height=180)
                st.caption("SpO₂ (%)")
                st.line_chart(recent.set_index("time")["spo2"], height=180)

    # 5. Nhật ký
    section("Nhật ký gần đây")
    only_alerts = st.toggle("Chỉ hiện cảnh báo", key="only_alerts")
    if ev.empty:
        st.markdown('<div class="muted">Chưa có sự kiện nào.</div>', unsafe_allow_html=True)
    else:
        due = ev[ev["kind"] == "due"]
        slot_map = dict(zip(due["event_id"], due["slot"]))
        med_map = dict(zip(due["event_id"], due["med"]))
        out = []
        for r in ev.iloc[::-1].itertuples():
            icon, text, tone = EVENT_INFO.get((r.kind, r.type), ("•", f"{r.kind}: {r.type}", "idle"))
            if only_alerts and tone not in ("bad", "warn"):
                continue
            med = r.med or med_map.get(r.event_id, "")
            slot = r.slot or slot_map.get(r.event_id, "")
            detail = " · ".join(x for x in (med, slot) if x)
            out.append(f'<div class="log-row"><div>{icon} {h(text)}'
                       f'<div class="muted">{h(detail)}</div></div>'
                       f'<div class="t">{h(when(r.time, now))}</div></div>')
            if len(out) >= 12:
                break
        if out:
            st.markdown("".join(out), unsafe_allow_html=True)
        else:
            st.markdown('<div class="muted">Không có cảnh báo nào.</div>', unsafe_allow_html=True)

    st.caption(f"Tự cập nhật mỗi 5 giây · {now:%H:%M:%S}")


# ---------- Tab lịch uống thuốc ----------
def validate(rows):
    items, errors, slots, used = [], [], set(), {}
    for r in rows:
        if not r["enabled"]:
            continue
        name = f"Ngăn {r['index']}"
        slot, med = r["slot"].strip(), r["med"].strip()
        if not slot:
            errors.append(f"{name}: thiếu tên buổi.")
        elif slot in slots:
            errors.append(f"{name}: tên buổi '{slot}' bị trùng.")
        slots.add(slot)
        if not r["days"]:
            errors.append(f"{name}: chưa chọn ngày nào.")
        if not (slot.isascii() and med.isascii()):
            errors.append(f"{name}: dùng chữ không dấu (màn hình LCD không hiển thị được tiếng Việt).")
        for d in r["days"]:
            key = (r["time"], d)
            if key in used:
                errors.append(f"{name}: trùng giờ {r['time']} với {used[key]}.")
                break
            used[key] = name
        items.append({"slot": slot, "time": r["time"],
                      "days": "".join(str(d) for d in sorted(r["days"])), "med": med})
    if not items:
        errors.append("Cần bật ít nhất một ngăn.")
    return items, errors


def schedule_editor():
    section("Lịch uống thuốc")
    st.caption("Giờ theo múi giờ Việt Nam. Ngăn nào tắt thì tủ sẽ không nhắc.")
    saved = load_schedule()
    with st.form("schedule_form"):
        rows = []
        for i in range(MAX_ITEMS):
            cur = saved[i] if i < len(saved) else DEFAULT_SCHEDULE[i]
            try:
                hh, mm = map(int, str(cur["time"]).split(":"))
            except (KeyError, ValueError):
                hh, mm = 8, 0
            with st.container(border=True):
                enabled = st.toggle(f"Ngăn {i + 1}", value=i < len(saved), key=f"en{i}")
                c1, c2 = st.columns(2)
                slot = c1.text_input("Tên buổi", value=str(cur.get("slot", "")), key=f"slot{i}")
                tm = c2.time_input("Giờ", value=dtime(hh, mm), step=300, key=f"time{i}")
                days = st.multiselect("Ngày trong tuần", options=list(DAY_OPTIONS),
                                      default=[int(d) for d in str(cur.get("days", "1234567")) if d in "1234567"],
                                      format_func=DAY_OPTIONS.get, key=f"days{i}")
                med = st.text_input("Tên thuốc", value=str(cur.get("med", "")), key=f"med{i}")
            rows.append({"index": i + 1, "enabled": enabled, "slot": slot,
                         "time": tm.strftime("%H:%M"), "days": days, "med": med})
        submitted = st.form_submit_button("Lưu và gửi xuống tủ thuốc", type="primary")

    if not submitted:
        return
    items, errors = validate(rows)
    if errors:
        for e in errors:
            st.error(e)
        return
    payload = {"version": int(time.time()), "items": items}
    try:
        publish.single(f"{TOPIC}/cmd/schedule", json.dumps(payload), qos=1, retain=True,
                       hostname=MQTT_HOST, port=MQTT_PORT,
                       auth={"username": MQTT_USER, "password": MQTT_PASS})
    except Exception as e:
        st.error(f"Không gửi được tới MQTT ({type(e).__name__}). Kiểm tra Mosquitto đang chạy.")
        return
    SCHEDULE_JSON.parent.mkdir(parents=True, exist_ok=True)
    SCHEDULE_JSON.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    st.success(f"Đã gửi lịch (phiên bản {payload['version']}) xuống tủ thuốc.")


# ---------- Trang chính ----------
st.markdown(CSS, unsafe_allow_html=True)
check_password()
st.markdown('<div class="app-title">Tủ thuốc thông minh</div>'
            '<div class="muted">Theo dõi liều thuốc và sức khỏe người dùng</div>', unsafe_allow_html=True)
tab1, tab2 = st.tabs(["Theo dõi", "Lịch uống thuốc"])
with tab1:
    live_view()
with tab2:
    schedule_editor()
"""Provision new devices and handle ownership transactions in the trusted worker."""
import hashlib
import re
import secrets
from datetime import timedelta
from firebase_admin import auth, firestore

def digest(code):
    return hashlib.sha256(code.strip().upper().encode()).hexdigest()

def sample():
    return [dict(slot='sang', time='08:00',days='1234567',med='Mẫu A',enabled=True),
            dict(slot='toi', time='20:00',days='1234567',med='Mẫu B',enabled=True)]

def registry(code, uid=None):
    return dict(secretHash=digest(code),state='ready',reserved=uid or '',model='Mô phỏng' if uid else 'ESP32-S3')

def process(db,tx,req,me,user,now,read,done,ids,edit):
    action=req['action']
    uid=me.id
    device=req['device']
    allowed=ids(user)
    owned=[x for x in user.get('ownedCabinetIds',[]) if x in allowed]
    def attach(ref,data,owner):
        links=list(dict.fromkeys(ids(data)+[device]))
        editors=list(dict.fromkeys(edit(data)+[device]))
        owners=[x for x in data.get('ownedCabinetIds',[]) if x!=device]
        tx.set(ref,dict(cabinetIds=links,cabinetId=links[0],editableCabinetIds=editors,
                        ownedCabinetIds=owners+([device] if owner else [])),merge=True)
    def detach():
        links=[x for x in allowed if x!=device]
        tx.update(me,dict(cabinetIds=links,cabinetId=links[0] if links else firestore.DELETE_FIELD,
                          editableCabinetIds=[x for x in edit(user) if x!=device],
                          ownedCabinetIds=[x for x in owned if x!=device]))
    if action=='prepare':
        device='sim_'+secrets.token_hex(5)
        code=secrets.token_hex(8).upper()
        tx.create(db.collection('devices').document(device),dict(**registry(code,uid),expires=now+timedelta(minutes=10)))
        return done(device=device,activation=code)
    if not re.fullmatch('[A-Za-z0-9_-]{1,64}',device):
        return done('Mã thiết bị không hợp lệ.')
    ref=db.collection('devices').document(device)
    cabinet=db.collection('cabinets').document(device)
    reg=read(ref)
    data=read(cabinet)
    sim=device.startswith('sim_')
    if action=='claim':
        if (reg.get('state')!='ready' or data or device in allowed or
            (sim and (reg.get('reserved')!=uid or reg.get('expires',now)<=now)) or
            not secrets.compare_digest(reg.get('secretHash',''),digest(req['code']))):
            return done('Mã không đúng, đã dùng hoặc tủ chưa được cấp mã kích hoạt.')
        tx.update(ref,dict(ownerUid=uid,state='claimed',secretHash=firestore.DELETE_FIELD,activatedAt=now))
        tx.create(cabinet,dict(ownerUid=uid,simulation=sim,model=reg['model'],activatedAt=now,online=sim,
                               items=sample() if sim else [],scheduleVersion=0))
        attach(me,user,True)
        return done(device=device)
    if device not in allowed or not data:return done('Bạn chưa được liên kết với tủ.')
    if action=='simSave':
        from family import validate
        rows=req.get('items')
        if not sim or not data.get('simulation') or device not in edit(user) or not validate(rows):
            return done('Không thể lưu lịch mô phỏng.')
        if req.get('base')!=data.get('scheduleVersion',0):return done('Lịch đã thay đổi. Hãy mở lại.')
        tx.update(cabinet,dict(items=rows,scheduleVersion=firestore.Increment(1)))
        return done()
    if device not in owned:
        if action=='unlink':
            detach()
            return done()
        return done('Chỉ chủ tủ mới có quyền này.')
    if data.get('ownerUid',uid)!=uid:return done('Chủ tủ đã thay đổi.')
    if action=='transfer':
        other=req['target']
        if other==uid or not re.fullmatch('[A-Za-z0-9_-]{1,128}',other):return done('Chọn một thành viên khác.')
        dest=db.collection('users').document(other)
        recipient=read(dest)
        if device not in ids(recipient):return done('Thành viên không còn liên kết.')
        person=auth.get_user(other)
        if person.disabled or not person.email_verified:return done('Người nhận chưa xác minh.')
        attach(dest,recipient,True)
        tx.update(me,dict(ownedCabinetIds=[x for x in owned if x!=device],
                          editableCabinetIds=[x for x in edit(user) if x!=device]))
        tx.update(cabinet,dict(ownerUid=other))
        tx.set(ref,dict(ownerUid=other,state='claimed'),merge=True)
        return done()
    if action=='reset':
        changes=dict(settings={},resetAt=now)
        if sim:changes.update(items=sample(),scheduleVersion=firestore.Increment(1))
        tx.update(cabinet,changes)
        return done()
    if action=='unlink':
        from google.cloud.firestore_v1.base_query import FieldFilter
        for field,op in [('cabinetId','=='),('cabinetIds','array_contains')]:
            if any(s.id!=uid for s in db.collection('users').where(filter=FieldFilter(field,op,device)).stream(transaction=tx)):
                return done('Hãy chuyển quyền sở hữu hoặc gỡ các thành viên trước.')
        detach()
        tx.update(cabinet,dict(ownerUid=firestore.DELETE_FIELD,archivedAt=now))
        tx.set(ref,dict(state='archived',ownerUid='',reserved=''),merge=True)
        tx.delete(db.collection('familyRoster').document(device))
        return done()
    return done('Yêu cầu không hợp lệ.')

if __name__=='__main__':
    import argparse, firebase_admin, qrcode
    from pathlib import Path
    parser=argparse.ArgumentParser(description='Cấp mã cho tủ mới, không ghi đè tủ cũ')
    parser.add_argument('device')
    device=parser.parse_args().device
    if not re.fullmatch('cabinet[0-9]{2,12}',device) or device=='cabinet01':raise SystemExit('Use a new cabinet ID')
    from runtime_config import load_config
    load_config()
    firebase_admin.initialize_app()
    db=firestore.client()
    code=secrets.token_hex(8).upper()
    @firestore.transactional
    def create(tx):
        if db.document('cabinets/'+device).get(transaction=tx).exists:raise SystemExit('Existing device')
        tx.create(db.document('devices/'+device),registry(code))
    folder=Path(__file__).parent/'data'/'activation'
    folder.mkdir(exist_ok=True,parents=True)
    import qrcode.image.svg
    create(db.transaction())
    qrcode.make('MEDDEVICE:'+device,image_factory=qrcode.image.svg.SvgPathFillImage).save(str(folder/(device+'.svg')))
    print('QR:',folder/(device+'.svg'))
    print('Private activation code (shown once):',code)

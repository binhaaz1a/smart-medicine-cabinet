"""Trusted worker for one-use, recipient-bound family invitations."""
import hashlib
import re
import secrets
import time
from datetime import datetime, timezone, timedelta
from firebase_admin import auth, firestore
from google.cloud.firestore_v1.base_query import FieldFilter
import qrcode

def norm(email):
    return email.strip().lower()

def key(email):
    return hashlib.sha256(norm(email).encode()).hexdigest()

def ids(user):
    return list(dict.fromkeys(x for x in [user.get('cabinetId'), *user.get('cabinetIds', [])]
                              if isinstance(x, str) and re.fullmatch('[a-zA-Z0-9_-]{1,64}', x)))

def edit(user):
    return [x for x in ids(user) if x in user.get('editableCabinetIds', [])]

def matrix(code):
    qr = qrcode.QRCode(box_size=1, border=4)
    qr.add_data('MEDCAB1:' + code)
    qr.make()
    return [''.join('1' if b else '0' for b in line) for line in qr.get_matrix()]

def handle(db, ref):
    uid = ref.id
    who = auth.get_user(uid)
    verified = who.email_verified and not who.disabled and who.email
    @firestore.transactional
    def apply(tx):
        now = datetime.now(timezone.utc)
        def read(r):
            return r.get(transaction=tx).to_dict() or {}
        req = read(ref)
        if req.get('state') != 'pending':
            return
        def done(msg='', **data):
            tx.set(ref, dict(state='error' if msg else 'done', message=msg,
                             at=now, nonce=req['nonce'], **data))
        if not verified or req.get("email")!=who.email or now-req['at']>timedelta(seconds=90):
            return done('Hãy xác minh email rồi thử lại. Yêu cầu cũ hết hạn sau 90 giây.')
        action = req['action']
        me = db.collection('users').document(uid)
        user = read(me)
        email = norm(who.email)
        target = norm(req['target'])
        device = req['device']
        role = req['role']
        if action in ('prepare','claim','transfer','reset','unlink','simSave'):
            from devices import process
            return process(db,tx,req,me,user,now,read,done,ids,edit)
        if action in ('check','join'):
            invref = db.collection('familyInvites').document(key(email))
            inv = read(invref)
            if inv.get('until',now) <= now or inv.get('state') != 'open':
                return done('Không có lời mời còn hiệu lực cho email này. Hãy xin mã mới.')
            if inv.get('attempts',0)>=5:
                return done('Đã nhập sai 5 lần. Hãy xin mã mới.')
            if not secrets.compare_digest(inv['code'].encode(),req['code'].encode()):
                tx.update(invref,{'attempts':firestore.Increment(1)})
                return done('Mã chưa đúng. Còn %d lần thử.' % (4-inv.get('attempts',0)))
            device = inv['device']
            if device in ids(user):
                return done('Bạn đã có quyền truy cập tủ này.')
            if action=='check':
                return done(device=device,role=inv['role'],ticket=inv['ticket'])
            if req['ticket']!=inv['ticket']:
                return done('Lời mời đã đổi. Hãy kiểm tra mã mới.')
            owner=read(db.collection('users').document(inv['owner']))
            if device not in owner.get('ownedCabinetIds',[]):
                return done('Quyền quản lý đã thay đổi.')
            tx.set(invref,dict(state='waiting',uid=uid,device=device,email=email,
                               owner=inv['owner'],role=inv['role'],until=inv['until'],ticket=inv['ticket']))
            tx.set(me,{'waitingInvite':{'device':device,'until':inv['until'],'ticket':inv['ticket']}},merge=True)
            return done(waiting=True)
        if device not in user.get('ownedCabinetIds',[]) or device not in ids(user):
            return done('Chỉ chủ tủ có thể quản lý thành viên.')
        if action=='invite':
            if target==email or not re.fullmatch(r'[^@\s/]+@[^@\s/]+\.[^@\s/]+',target) or role not in ('view','edit'):
                return done('Hãy nhập email khác với email chủ tủ.')
            invref=db.collection('familyInvites').document(key(target))
            old=read(invref)
            if old.get('until',now)>now and (old.get('owner')!=uid or old.get('state')=='waiting'):
                return done('Email này đang có lời mời. Hãy xử lý hoặc đợi hết hạn.')
            code='%06d'%secrets.randbelow(1000000)
            until=now+timedelta(minutes=10)
            tx.set(invref,dict(state='open',device=device,owner=uid,role=role,
                               code=code,email=target,until=until,ticket=secrets.token_hex(16),attempts=0))
            return done(code=code,until=until,qr=matrix(code))
        if action in ('cancel','approve','deny'):
            invref=db.collection('familyInvites').document(key(target))
            inv=read(invref)
            if inv.get('owner')!=uid or inv.get('device')!=device or inv['ticket']!=req['ticket']:
                return done('Lời mời đã thay đổi.')
            if action=='cancel':
                if inv['state']!='open':return done('Hãy tải lại danh sách.')
                tx.delete(invref)
                return done()
            if inv['state']!='waiting' or inv['until']<=now:
                return done('Yêu cầu đã hết hạn.')
            other=inv['uid']
            person=auth.get_user(other)
            if action=='approve' and (person.disabled or not person.email_verified or norm(person.email or '')!=target):
                return done('Email đã thay đổi hoặc chưa xác minh.')
            role=inv['role']
        elif action in ('role','remove'):
            other=req['target']
            if not re.fullmatch('[A-Za-z0-9_-]{1,128}',other) or role not in ('view','edit'):
                return done('Thành viên không hợp lệ.')
        else:
            return done('Thao tác không hợp lệ.')
        member=db.collection('users').document(other)
        data=read(member)
        allowed=ids(data)
        if other==uid or device in data.get('ownedCabinetIds',[]):
            return done('Không thể thay đổi chủ tủ.')
        changes={}
        if action in ('approve','deny'):
            if data.get('waitingInvite',{}).get('ticket')!=inv['ticket'] or device in allowed:
                return done('Yêu cầu không còn hiệu lực.')
            tx.delete(invref)
            changes['waitingInvite']=firestore.DELETE_FIELD
            if action=='deny':
                tx.update(member,changes)
                return done()
            allowed.append(device)
        elif device not in allowed:
            return done('Người này không thuộc tủ.')
        if action=='remove':
            allowed.remove(device)
        editors=[x for x in edit(data) if x!=device]
        if role=='edit' and action!='remove':
            editors.append(device)
        changes.update(cabinetIds=allowed,editableCabinetIds=editors,
                       cabinetId=allowed[0] if allowed else firestore.DELETE_FIELD)
        tx.update(member,changes)
        done()
    apply(db.transaction())

def serve(db):
    # Only system-owned roster documents expose email addresses to the relevant owner.
    def roster(device):
        users=db.collection('users')
        members={}
        for field,op in [('cabinetId','=='),('cabinetIds','array_contains')]:
            for s in users.where(filter=FieldFilter(field,op,device)).stream():
                if s.id in members:continue
                data=s.to_dict()
                try: email=auth.get_user(s.id).email or 'Chưa có email'
                except auth.UserNotFoundError:email='Tài khoản đã xóa'
                members[s.id]=dict(uid=s.id,email=email,role='owner' if device in data.get('ownedCabinetIds',[]) else 'edit' if device in edit(data) else 'view')
        invites=[{k:v for k,v in s.to_dict().items() if k in ('role','state','email','until','ticket')}
                 for s in db.collection('familyInvites').where(filter=FieldFilter('device','==',device)).stream() if s.get('until')>datetime.now(timezone.utc)]
        db.collection('familyRoster').document(device).set(dict(members=list(members.values()),invites=invites))
    def listen(snaps,changes,stamp):
        for change in changes:
            if change.type.name=='REMOVED':continue
            snap=change.document
            try:
                handle(db,snap.reference)
                req=snap.to_dict()
                device=req.get('device')
                if req.get('action')=='join':
                    device=(db.collection('users').document(snap.id).get().to_dict() or {}).get('waitingInvite',{}).get('device')
                if device and req['action'] not in ('simSave','reset') and re.fullmatch('[a-zA-Z0-9_-]{1,64}',device) and (cab:=db.collection('cabinets').document(device).get().to_dict()) and not cab.get('archivedAt'):
                    roster(device)
            except Exception as exc:
                print('Family request:',type(exc).__name__,flush=True)
                try:
                    snap.reference.update({'state':'error','message':'Chưa xử lý được. Hãy thử lại.'},option=db.write_option(last_update_time=snap.update_time))
                except Exception:pass
    while True:
        try:
            watch=db.collection('familyTasks').where(filter=FieldFilter('state','==','pending')).on_snapshot(listen)
            print('Family service online',flush=True)
            while watch.is_active:time.sleep(5)
        except Exception as exc:print('Family listener:',type(exc).__name__,flush=True)
        time.sleep(5)

if __name__=='__main__':
    import msvcrt
    from pathlib import Path
    path=Path(__file__).parent/'data'
    path.mkdir(exist_ok=True)
    lock=(path/'membership.lock').open('a+b')
    try:msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1)
    except OSError:raise SystemExit('Already running')
    import firebase_admin
    from runtime_config import load_config
    load_config()
    firebase_admin.initialize_app()
    database=firestore.client()
    serve(database)

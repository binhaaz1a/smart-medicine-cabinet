"""One-time provisioning for the two existing cabinets. Never infer ownership in clients."""
import os
import firebase_admin
from firebase_admin import firestore
from membership import ids,edit
firebase_admin.initialize_app()
db=firestore.client()
if db.project!=os.environ.get('MIGRATION_PROJECT_ID'):raise SystemExit('Wrong project')
devices=['cabinet01','demo02']
@firestore.transactional
def provision(tx):
    people=list(db.collection('users').stream(transaction=tx))
    owners=[p for p in people if set(edit(p.to_dict()))==set(devices) and p.to_dict().get('cabinetId')=='cabinet01']
    if len(owners)!=1 or owners[0].id != os.environ.get('MIGRATION_OWNER_UID'):raise SystemExit('Check owner')
    p=owners[0]
    if any(ids(other.to_dict()) for other in people if other.id!=p.id):raise SystemExit('Check existing memberships')
    if p.to_dict().get('ownedCabinetIds'):raise SystemExit('Already provisioned')
    for device in devices:
        tx.create(db.collection('familyRoster').document(device),dict(members=[dict(uid=p.id,email='Chủ tủ',role='owner')],invites=[]))
    tx.update(p.reference,dict(ownedCabinetIds=devices))
provision(db.transaction())
print('Provisioned owner for two cabinets')

"""Offline membership flow. No network, Auth accounts or device actions."""
from types import SimpleNamespace
from unittest.mock import patch
import membership as m

class Ref:
    def __init__(self,path):
        self.path=path
        self.id=path.split('/')[-1]
    def document(self,key):return Ref(self.path+'/'+key)
    def get(self,transaction):return SimpleNamespace(to_dict=lambda:dict(transaction.data.get(self.path,{})))

class Store:
    def __init__(self):
        self.data={'users/owner':{'ownedCabinetIds':['demo02'],'cabinetIds':['demo02']}}
    def transaction(self):return self
    def collection(self,key):return Ref(key)
    def set(self,r,v,merge=False):
        if not merge:self.data[r.path]={}
        self.update(r,v)
    def update(self,r,v):
        d=self.data.setdefault(r.path,{})
        for k,x in v.items():
            if x is m.firestore.DELETE_FIELD:d.pop(k,None)
            elif isinstance(x,m.firestore.Increment):d[k]=d.get(k,0)+x.value
            else:d[k]=x
    def delete(self,r):del self.data[r.path]

def test_access():
    db=Store()
    def user(uid):return SimpleNamespace(email=uid+'@example.invalid',email_verified=uid!='unknown',disabled=False)
    def job(uid,action,**fields):
        r=Ref('familyTasks/'+uid)
        v=dict(email=user(uid).email,at=m.datetime.now(m.timezone.utc),state='pending',action=action,nonce='1',device='demo02',target=user('guest').email,code='',role='view',ticket='')
        db.set(r,{**v,**fields})
        m.handle(db,r)
        return db.data[r.path]
    with patch.object(m.auth,'get_user',user),patch.object(m.firestore,'transactional',lambda f:f):
        assert job('unknown','check')['state']=='error'
        assert job('guest','invite')['state']=='error'
        code=job('owner','invite')['code']
        bad='000000' if code!='000000' else '111111'
        for _ in range(5):assert job('guest','check',code=bad)['state']=='error'
        assert job('guest','check',code=code)['state']=='error'
        code=job('owner','invite')['code']
        assert job('other','check',code=code)['state']=='error'
        ticket=job('guest','check',code=code)['ticket']
        assert job('guest','join',ticket=ticket,code=code,role='edit')['waiting']
        assert job('guest','join',ticket=ticket,code=code)['state']=='error'
        assert not m.ids(db.data['users/guest'])
        assert job('owner','approve',ticket=ticket)['state']=='done'
        guest=db.data['users/guest']
        assert m.ids(guest)==['demo02'] and not m.edit(guest)
        assert job('owner','role',target='guest',role='edit')['state']=='done'
        assert m.edit(guest)==['demo02']
        assert job('owner','remove',target='guest')['state']=='done'
        assert not m.ids(guest)
        code=job('owner','invite')['code']
        db.data['familyInvites/'+m.key(user('guest').email)]['until']=m.datetime.now(m.timezone.utc)
        assert job('guest','check',code=code)['state']=='error'
        print('Offline membership checks OK')
if __name__=='__main__':test_access()

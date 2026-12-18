"""Local ownership checks with an in-memory Firestore stand-in."""
from test_membership import Store,Ref,SimpleNamespace,patch,m
from devices import registry,sample
class DB(Store):
    def delete(self,r):self.data.pop(r.path,None)
    def create(self,r,v):
        assert r.path not in self.data
        self.set(r,v)
    def collection(self,key):
        class Query(Ref):
            def where(self,filter):
                self.f=filter
                return self
            def stream(self,transaction):
                for k,v in transaction.data.items():
                    if k.startswith('users/') and self.f.value in m.ids(v):yield Ref(k)
        return Query(key)
def test_devices():
    db=DB()
    def user(uid):return SimpleNamespace(email=uid+'@example.invalid',email_verified=True,disabled=False)
    def job(uid,action,device='',**fields):
        r=Ref('familyTasks/'+uid)
        v=dict(email=user(uid).email,at=m.datetime.now(m.timezone.utc),state='pending',action=action,nonce='1',device=device,target='',code='',role='view',ticket='')
        db.set(r,{**v,**fields})
        m.handle(db,r)
        return db.data[r.path]
    with patch.object(m.auth,'get_user',user),patch.object(m.firestore,'transactional',lambda f:f):
        tmp=job('first','prepare')
        device=tmp['device']
        code=tmp['activation']
        assert job('other','claim',device,code=code)['state']=='error'
        assert job('first','claim',device,code=code)['state']=='done'
        assert job('first','claim',device,code=code)['state']=='error'
        db.data['devices/cabinet99']=registry('ABCDE01234567890')
        assert job('first','claim','cabinet99',code='0000000000000000')['state']=='error'
        assert job('first','claim','cabinet99',code='ABCDE01234567890')['state']=='done'
        assert job('other','claim','cabinet99',code='ABCDE01234567890')['state']=='error'
        assert len(m.ids(db.data['users/first']))==2
        assert job('first','simSave',device,base=0,items=sample()[:1])['state']=='done'
        assert job('first','reset',device)['state']=='done'
        assert len(db.data['cabinets/'+device]['items'])==2
        assert job('first','transfer',device,target='other')['state']=='error'
        db.data['users/other']={'cabinetIds':[device]}
        assert job('first','unlink',device)['state']=='error'
        assert job('first','transfer',device,target='other')['state']=='done'
        assert job('first','reset',device)['state']=='error'
        assert job('first','unlink',device)['state']=='done'
        assert job('other','unlink',device)['state']=='done'
        assert m.ids(db.data['users/first'])==['cabinet99']
        print('Device access checks passed')
if __name__=='__main__':test_devices()

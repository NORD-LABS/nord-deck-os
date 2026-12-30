import os,sys,ctypes,traceback
lib=ctypes.CDLL(None)
for fs,folder in [(b'proc',b'/proc'),(b'devtmpfs',b'/dev'),(b'sysfs',b'/sys')]:
 lib.mount(fs,folder,fs,0,None)
sys.path.insert(0,'/opt/phoenix')
try:
 from engine import *
 import io
 src=Path('/NORD-DECK-BACKUP');src.mkdir()
 home=Path('/home/deck');home.mkdir(parents=True)
 hashes={}
 def pack(name,paths):
    path=src/(name+'.tar.zst')
    with tarfile.open(path,'w:zst') as a:
        for p in paths:
            t=tarfile.TarInfo(p);t.size=4;a.addfile(t,io.BytesIO(b'test'))
    hashes[name]=(path.name,hashlib.sha256(path.read_bytes()).hexdigest())
 for entries in PLAN.values():
    for name,folder,roots in entries:
        if name in hashes:continue
        paths=[(r if r!='*' else 'emulator')+'/data' for r in roots]
        if name=='steam-userdata':paths=['userdata/1/config/shortcuts.vdf']
        if name=='localshare-emu':paths+=['.local/share/longshot-deck-install/profile/saves/save/1/slot_00/progress.sav']
        if name=='decky':paths+=['homebrew/plugins/Unifideck/main.py']
        pack(name,paths)
 Path('/opt/phoenix/archives.sha256').write_text(''.join(h+'  '+r+'\n' for r,h in hashes.values()))
 os.environ.update(QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software',QML_DISABLE_DISK_CACHE='1',HOME='/home/deck',XDG_CACHE_HOME='/tmp/xdg-cache',QT_PLUGIN_PATH='/usr/lib/qt6/plugins',QML_IMPORT_PATH='/usr/lib/qt6/qml')
 def run(*args):return subprocess.run(args,timeout=12).returncode
 assert run('/opt/phoenix/phoenix',str(src),'--smoke')==0
 assert not list(home.iterdir()), list(home.iterdir())
 assert run('/usr/bin/python3','/opt/phoenix/engine.py',str(src),'apply','longshot')!=0
 # Simulate exFAT microSD (non-executable phoenix on card) + bootstrap.sh
 card_rec=Path('/mnt/sd/NORD-RECOVERY');card_rec.mkdir(parents=True)
 for f in ('phoenix','Main.qml','engine.py','archives.sha256','bootstrap.sh','RAYMAN-GUIDE.md'):
    shutil.copy2('/opt/phoenix/'+f,card_rec/f)
 os.chmod(card_rec/'phoenix',0o644)
 (card_rec/'phoenix.sha256').write_text(''.join(hashlib.sha256((card_rec/f).read_bytes()).hexdigest()+'  '+f+'\n' for f in ('phoenix','Main.qml','engine.py','archives.sha256','RAYMAN-GUIDE.md')))
 assert run('/bin/bash',str(card_rec/'bootstrap.sh'),str(src),'--smoke')==0
 assert not list(home.iterdir())
 print('QML_DRY_LOCK_BOOTSTRAP_OK')
 def quiet(*a):pass
 def test():return restore(src,home,list(PLAN),True,hashes,quiet)
 assert test()['new']>8
 assert test()['new']==0
 save=next(home.rglob('progress.sav'));save.write_bytes(b'ORIGINAL')
 (home/'Games/Longshot/data').unlink()
 result=test();assert result['conflicts']==1 and result['new']==1 and save.read_bytes()==b'ORIGINAL'
 print('RESTORE_RESUME_CONFLICT_OK')
 (src/'longshot.tar.zst').write_bytes(b'invalid')
 try:test();raise AssertionError()
 except ValueError:pass
 pack('longshot',['../escape'])
 try:test();raise AssertionError()
 except ValueError:pass
 pack('longshot',['Longshot/redirect/file'])
 (home/'Games/Longshot/redirect').symlink_to('/tmp')
 try:test();raise AssertionError()
 except ValueError:pass
 assert not Path('/tmp/file').exists()
 print('VM_PASS')
except BaseException:traceback.print_exc()
lib.reboot(0x4321fedc)

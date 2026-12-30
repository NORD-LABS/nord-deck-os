import hashlib, json, os, sys, subprocess, tarfile, tempfile, shutil, stat, time, pwd
from pathlib import Path
from contextlib import closing, contextmanager

BASE=Path(__file__).resolve().parent
RELEASED=True
OTA_UNITS=('nord-update-healthcheck.service','nord-updated.service')
OTA_BIN=Path('/usr/local/bin/nord-updated')

@contextmanager
def open_tar_zst(f):
    if 'zst' in tarfile.TarFile.OPEN_METH:
        with tarfile.open(fileobj=f,mode='r|zst',stream=True) as archive:
            yield archive
        return
    proc=subprocess.Popen(['zstd','-dc'],stdin=f,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    try:
        with tarfile.open(fileobj=proc.stdout,mode='r|') as archive:
            yield archive
    finally:
        if proc.stdout: proc.stdout.close()
        err=proc.stderr.read().decode(errors='replace') if proc.stderr else ''
        rc=proc.wait()
        if rc!=0: raise IOError('Décompression zstd échouée · '+err.strip())
PLAN={
 'longshot':[('longshot','Games',['Longshot']),('localshare-emu','',['.local/share/longshot-deck-install'])],
 'decky':[('decky','',['homebrew'])],
 'unifideck':[('decky','',['homebrew/plugins/Unifideck','homebrew/data/Unifideck','homebrew/settings/Unifideck']),('emu-configs','.config',['unifideck'])],
 'steam':[('steam-userdata','.local/share/Steam',['userdata'])],
 'emu':[('appimages','',['Applications']),('retroarch','.var/app',['org.libretro.RetroArch']),('flatpak-emus','.var/app',['*']),('emudeck','',['emudeck','.config/EmuDeck']),('es-de','',['ES-DE']),('emu-configs','.config',['Cemu','PCSX2','Ryujinx','Vita3K','azahar-emu','rpcs3','steam-rom-manager','dolphinrc']),('localshare-emu','',['.local/share/Cemu','.local/share/azahar-emu','.local/share/dolphin','.local/share/duckstation','.supermodel']),('shadps4-data','.local/share',['shadPS4'])],
 'rayman':[]}
def emit(n,msg):
    print(str(n)+' '+json.dumps(msg,ensure_ascii=False),flush=True)
def digest(f):
    f.seek(0)
    return hashlib.file_digest(f,'sha256').hexdigest()
def guard(path,root,make=False):
    cur=root
    for part in path.relative_to(root).parts:
        if part in ('..','.'): raise ValueError('Chemin refusé')
        cur=cur/part
        if cur.is_symlink(): raise ValueError('Lien refusé '+str(cur))
        if make:cur.mkdir(exist_ok=True)
        if cur.exists() and not cur.is_dir():raise ValueError('Dossier en conflit '+str(cur))
def members_of(archive,roots,name,counts):
    # Passe de validation · un seul chemin dangereux refuse l'archive entière
    # avant la moindre écriture. / Validation pass · a single dangerous path
    # refuses the whole archive before anything is written.
    wanted=[]
    for m in archive:
        p=Path(m.name)
        if p.is_absolute() or '..' in p.parts:raise ValueError('Archive refusée · chemin dangereux / archive refused · dangerous path · '+m.name)
        if not any(r=='*' or p.is_relative_to(r) for r in roots):continue
        if name=='steam-userdata' and (len(p.parts)<3 or p.parts[2] not in ('config','241100','760-controller')):continue
        if m.isdir():continue
        if not m.isfile():
            counts['links']+=1
            continue
        wanted.append(m.name)
    return wanted

def restore(src,home,selected,write,hashes,report=emit):
    jobs={}
    for key in selected:
        for name,folder,roots in PLAN[key]:
            jobs.setdefault(name,(folder,set()))[1].update(roots)
    sources={}
    for i,name in enumerate(jobs):
        rel,expected=hashes[name]
        path=src/rel
        if path.resolve()!=path or not path.is_file():raise ValueError('Archive absente ou lien '+rel)
        report(int(30*i/len(jobs)),'SHA-256 · '+name)
        with path.open('rb') as f:
            if digest(f)!=expected:raise ValueError('SHA-256 incorrect · '+name)
            sources[name]=(path,os.fstat(f.fileno()))
    # All archives must pass before any restored file is created.
    counts=dict(new=0,same=0,conflicts=0,links=0,bytes_new=0)
    state=home/'.local/state/nord-phoenix'
    if write: guard(state,home,True)
    for i,(name,(folder,roots)) in enumerate(jobs.items()):
        path,original=sources[name]
        with path.open('rb') as f:
            st=os.fstat(f.fileno())
            if (st.st_ino,st.st_dev,st.st_mtime_ns,st.st_size)!=(original.st_ino,original.st_dev,original.st_mtime_ns,original.st_size): raise ValueError('Source modifiée')
            with open_tar_zst(f) as archive:
                wanted=set(members_of(archive,roots,name,counts))
            f.seek(0)
            last=-1
            with open_tar_zst(f) as archive:
                for m in archive:
                    if m.name not in wanted:continue
                    p=Path(m.name)
                    dst=home/folder/p
                    guard(dst.parent,home,write)
                    if dst.is_symlink():raise ValueError('Lien cible refusé')
                    existing=dst.exists()
                    if existing and not dst.is_file():raise ValueError('Conflit '+m.name)
                    if write and not existing and shutil.disk_usage(dst.parent).free<m.size+1024**3:raise ValueError('Espace insuffisant')
                    tmp=None
                    try:
                        if write and not existing:
                            tmp=tempfile.NamedTemporaryFile(dir=dst.parent,prefix='.phoenix-',delete=False)
                        h=hashlib.sha256()
                        with archive.extractfile(m) as data:
                            while block:=data.read(4*1024**2):
                                h.update(block)
                                if tmp: tmp.write(block)
                                n=30+int(68*(i+f.tell()/st.st_size)/len(jobs))
                                if n!=last: report(n,'Lecture · '+name+' · '+p.name);last=n
                        if existing:
                            with dst.open('rb') as old:same=digest(old)==h.hexdigest()
                            status='same' if same else 'conflicts'
                            if not same:
                                # Jamais d'écrasement · le plus récent est indiqué.
                                # / Never clobbered · the newer side is reported.
                                newer='local' if dst.stat().st_mtime>=m.mtime else 'archive'
                                report(last,'Conflit · conservé sans remplacement / conflict · local copy kept (plus récent / newer: '+newer+') · '+m.name)
                        else:
                            status='new'
                            counts['bytes_new']+=m.size
                            if tmp:
                                tmp.flush();os.fsync(tmp.fileno());tmp.close()
                                os.chmod(tmp.name,0o700 if m.mode&0o111 else 0o600)
                                with open(tmp.name,'rb') as check:
                                    if digest(check)!=h.hexdigest():raise IOError('Relecture échouée')
                                os.link(tmp.name,dst)
                        counts[status]+=1
                        if write:
                            with (state/'journal.jsonl').open('a') as j:
                                print(json.dumps([time.time(),name,str(dst.relative_to(home)),status,h.hexdigest()]),file=j)
                    finally:
                        if tmp:
                            tmp.close()
                            Path(tmp.name).unlink(missing_ok=True)
        report(30+int(68*(i+1)/len(jobs)),'Archive vérifiée · '+name)
    if not write:
        # Estimation espace/durée · aucune écriture en simulation.
        # / Space & duration estimate · nothing is written in dry-run.
        free=shutil.disk_usage(home).free
        mib=counts['bytes_new']/1024**2
        minutes=counts['bytes_new']/(40*1024**2)/60
        warn=' · ESPACE INSUFFISANT / NOT ENOUGH SPACE' if counts['bytes_new']+1024**3>free else ''
        report(97,'Estimation / estimate · {new} fichiers · {mib:.0f} Mio · ~{mn:.0f} min · libre / free {gio:.1f} Gio{warn}'.format(mib=mib,mn=minutes,gio=free/1024**3,warn=warn,**counts))
    report(98,'Nouveaux {new} · identiques {same} · conflits préservés {conflicts} · liens ignorés {links}'.format(**counts))
    return counts

def system(*args):
    return subprocess.run(args,capture_output=True,text=True,check=True).stdout.strip()
def inspect_ota(report=emit):
    if OTA_BIN.is_file():
        src=OTA_BIN.read_text(errors='replace')
        vuln='TemporaryDirectory' in src and 'ensure_snapshots_topology' in src
        report(0,'OTA · moteur vulnérable détecté (sera neutralisé)' if vuln else 'OTA · moteur local sans défaut TemporaryDirectory')
    else:
        report(0,'OTA · /usr/local/bin/nord-updated absent sur cette machine')

def quarantine():
    # Fixed commands only. Never execute a privileged helper from the card.
    def masked(u):
        return system('systemctl','show',u,'-p','ActiveState','--value')=='inactive' and system('systemctl','show',u,'-p','LoadState','--value')=='masked'
    if not all(masked(u) for u in OTA_UNITS):
        system('pkexec','/usr/bin/systemctl','mask','--now',*OTA_UNITS)
    for unit in OTA_UNITS:
        if not masked(unit):
            raise RuntimeError('Blocage OTA impossible · '+unit)
def main():
    src=Path(sys.argv[1]).resolve(strict=True)
    write=sys.argv[2]=='apply'
    selected=sys.argv[3:]
    if not selected or set(selected)-PLAN.keys():raise ValueError('Sélection invalide')
    home=Path(pwd.getpwuid(os.getuid()).pw_dir)
    if write and (not RELEASED or os.getuid()==0 or home!=Path('/home/deck')):raise PermissionError('Restauration verrouillée · accord NVMe requis')
    if src.name!='NORD-DECK-BACKUP' or src.is_relative_to(home):raise ValueError('Carte attendue')
    if write:
        if system('findmnt','-rn','-M','/home','-o','FSTYPE,FSROOT')!='btrfs /@home':raise ValueError('Montage /home inattendu')
        tx=Path('/var/lib/nord-update/transaction.json')
        if tx.exists():
            state=home/'.local/state/nord-phoenix'
            guard(state,home,True)
            try: shutil.copy2(tx,state/'ota-transaction-backup.json')
            except OSError: pass
            emit(0,'OTA · transaction.json sauvegardée avant neutralisation')
        if subprocess.run(['pgrep','-x','steam|steamwebhelper|PluginLoader']).returncode!=1:raise ValueError('Fermer Steam et Decky avant de restaurer')
        quarantine()
        emit(0,'OTA · services nord-updated neutralisés')
    else:
        emit(0,'Simulation · aucune écriture ni neutralisation exécutée')
        inspect_ota()
    hashes={}
    for line in (BASE/'archives.sha256').read_text().splitlines():
        sha,rel=line.split('  ',1);hashes[Path(rel).name[:-8]]=(rel,sha)
    result=restore(src,home,selected,write,hashes)
    if 'rayman' in selected:
        emit(99,'Rayman Legends · 1) Vérifier le compte Ubisoft Connect sur un autre appareil avant synchronisation.')
        emit(99,'Rayman Legends · 2) Réinstaller Ubisoft Connect et Rayman via UnifiDeck seulement après accord.')
        emit(99,'Rayman Legends · 3) En cas de conflit cloud, ne jamais écraser automatiquement : comparer les dates.')
    emit(100,'Simulation terminée' if not write else 'Copie terminée · consulter les conflits et les étapes manuelles')
if __name__=='__main__':
    try:main()
    except Exception as e:emit(0,'Arrêt · '+str(e));sys.exit(1)

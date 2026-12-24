import os,sys,io,json,hashlib,tarfile,subprocess,re,pathlib
from nacl.public import PrivateKey,PublicKey,SealedBox
tok=os.environ.get('KAGGLE_API_TOKEN','').strip()
out=pathlib.Path('out'); out.mkdir(exist_ok=True)
if not tok: (out/'state').write_text('no-secret'); print('no secret'); sys.exit()
sk=PrivateKey(hashlib.sha256(b'film-job-v1'+tok.encode()).digest())
(out/'runner.pub').write_text(bytes(sk.public_key).hex())
act=open('action').read().strip(); log=''; res=pathlib.Path('res'); res.mkdir()
def sh(*a):
    global log
    r=subprocess.run(a,capture_output=True,text=True); t=(r.stdout+r.stderr).replace(tok,'***'); log+='$ '+' '.join(a)+'\n'+t+'\n'; return t
if act!='key':
    t=sh('kaggle','config','view'); m=re.search(r'username:\s*(\S+)',t); u=m.group(1) if m else ''
    if act=='submit':
        d=SealedBox(sk).decrypt(open('payload.bin','rb').read())
        tarfile.open(fileobj=io.BytesIO(d)).extractall('work',filter='data')
        subprocess.run([sys.executable,'build.py',u],cwd='work',check=True)
        sh('kaggle','kernels','push','-p','work/kernel','--accelerator','NvidiaTeslaT4')
        import time; time.sleep(40)
    ref=u+'/moon-hero-film'
    if act=='fetch': sh('kaggle','kernels','output',ref,'-p','res')
    sh('kaggle','kernels','status',ref); sh('kaggle','quota')
(res/'log.txt').write_text(log or 'key ready')
b=io.BytesIO(); t=tarfile.open(fileobj=b,mode='w:gz'); t.add('res',arcname='res'); t.close()
c=SealedBox(PublicKey(bytes.fromhex(open('reader.pub').read().strip()))).encrypt(b.getvalue())
for i in range(0,len(c),45_000_000): (out/f'result.{i//45_000_000:03d}').write_bytes(c[i:i+45_000_000])
(out/'state').write_text(act+'-done'); print('done')

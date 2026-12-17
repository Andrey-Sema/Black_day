"""Private intra-run courier for the Black Day beta; never upload the plaintext directories."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile

HERE = Path(__file__).resolve().parent
CERT = HERE / 'internal_beta_owner.crt'
EXE = 'BlackDay.exe'
DLL = 'libblackday.windows.template_release.x86_64.dll'
RUNTIME = {EXE, DLL, 'BlackDayUpdater.exe'}
DOCS = {'README.txt', 'BUILD_INFO.txt', 'KNOWN_ISSUES.txt'}

def checked(*args, **kwargs):
    return subprocess.run([str(x) for x in args], check=True, **kwargs)

def ssl():
    if os.name == 'nt':
        git_ssl = Path(os.environ['ProgramFiles']) / 'Git/usr/bin/openssl.exe'
        if git_ssl.exists():
            return str(git_ssl)
    return 'openssl'

def new_recipient(folder):
    folder.mkdir(exist_ok=False, parents=True)
    checked(ssl(), 'req', '-x509', '-newkey', 'rsa:3072', '-sha256', '-days', '2', '-nodes',
            '-keyout', folder/'verify.key', '-out', folder/'verify.crt', '-subj', '/CN=BlackDay disposable CI verify')
    if os.name != 'nt':
        (folder/'verify.key').chmod(0o600)

def seal(src, dst, cert):
    checked(ssl(), 'cms', '-encrypt', '-binary', '-aes-256-gcm', '-outform', 'DER',
            '-in', src, '-out', dst, '-recip', cert, '-keyopt', 'rsa_padding_mode:oaep',
            '-keyopt', 'rsa_oaep_md:sha256', '-keyopt', 'rsa_mgf1_md:sha256')

def unseal(src, dst, folder):
    checked(ssl(), 'cms', '-decrypt', '-binary', '-inform', 'DER', '-in', src, '-out', dst,
            '-recip', folder/'verify.crt', '-inkey', folder/'verify.key')

def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()

def unpack_exact(src, folder, names):
    folder.mkdir(exist_ok=False, parents=True)
    with zipfile.ZipFile(src) as z:
        if set(z.namelist()) != set(names) or len(z.namelist()) != len(names):
            raise ValueError(f'unexpected archive members: {z.namelist()}')
        for name in names:
            # names originate from constant allowlists (never a path from an archive).
            with z.open(name) as fin, (folder/name).open('xb') as fout:
                shutil.copyfileobj(fin, fout)

def runtime_zip(folder):
    hits = list(folder.glob('BlackDay-*-Windows-x64.zip'))
    if len(hits) != 1 or not re.fullmatch(r'BlackDay-[0-9A-Za-z.-]+-Windows-x64\.zip', hits[0].name):
        raise ValueError('expected one release ZIP')
    return hits[0]

def transfer_in(folder, work, cert):
    zpath = runtime_zip(folder)
    if (folder/'commit.txt').read_text().strip() != os.environ['GITHUB_SHA']:
        raise ValueError('input commit mismatch')
    with zipfile.ZipFile(work/'transport.zip', 'x', compression=zipfile.ZIP_STORED) as z:
        for f in [zpath, folder/'old.dll', folder/'windows-x64.json', folder/'commit.txt']:
            z.write(f, f.name)
    seal(work/'transport.zip', work/'candidate.cms', cert)

def transfer_out(der, work):
    unseal(der, work/'received.zip', work/'ephemeral')
    with zipfile.ZipFile(work/'received.zip') as z:
        roots = [n for n in z.namelist() if re.fullmatch(r'BlackDay-[0-9A-Za-z.-]+-Windows-x64\.zip', n)]
    if len(roots) != 1:
        raise ValueError('transport missing a unique scoped release ZIP')
    output = work/'candidate'
    unpack_exact(work/'received.zip', output, {roots[0], 'old.dll', 'windows-x64.json', 'commit.txt'})
    if (output/'commit.txt').read_text().strip() != os.environ['GITHUB_SHA']:
        raise ValueError('decrypted candidate commit mismatch')
    manifest = json.loads((output/'windows-x64.json').read_text('utf-8'))
    if sha(output/roots[0]) != manifest['sha256'] or (output/roots[0]).stat().st_size != manifest['size']:
        raise ValueError('decrypted release manifest mismatch')

def receive(suffix, member, out):
    # Only gh's GITHUB_TOKEN for this read-only run, not a PAT or an owner secret.
    repo, run, attempt = [os.environ[k] for k in ('GITHUB_REPOSITORY', 'GITHUB_RUN_ID', 'GITHUB_RUN_ATTEMPT')]
    name = f'bd-{suffix}-{run}-{attempt}'
    list_api = f'repos/{repo}/actions/runs/{run}/artifacts?name={name}&per_page=100'
    until = time.monotonic() + 60*60
    while time.monotonic() < until:
        proc = subprocess.run(['gh', 'api', list_api], capture_output=True, text=True, timeout=45)
        if proc.returncode == 0:
            found = [a for a in json.loads(proc.stdout).get('artifacts', []) if a['name']==name and not a['expired']]
            if len(found)>1: raise ValueError('ambiguous artifact')
            if found:
                if (found[0].get('workflow_run') or {}).get('head_sha', os.environ['GITHUB_SHA']) != os.environ['GITHUB_SHA']:
                    raise ValueError('artifact SHA mismatch')
                with tempfile.TemporaryDirectory() as d:
                    pack = Path(d)/'artifact.zip'
                    with pack.open('xb') as sink:
                        checked('gh', 'api', f"repos/{repo}/actions/artifacts/{int(found[0]['id'])}/zip", stdout=sink, timeout=300)
                    unpack_exact(pack, Path(d)/'checked', {member})
                    shutil.copyfile(Path(d)/'checked'/member, out)
                    return
        time.sleep(10)
    raise TimeoutError(f'timed out waiting for {name}; no unencrypted fallback')

def test_final_title(exe, out):
    env = os.environ.copy()
    for key in ('APPDATA','LOCALAPPDATA'):
        d = out/key; d.mkdir(parents=True)
        env[key] = str(d.resolve())
    trace, log = out/'title.trace', out/'title.log'
    from release_playability import title_evidence
    try:
        checked(exe, '--windowed', '--resolution', '640x360', '--audio-driver', 'Dummy',
                '--log-file', log.resolve(), '--',
                '--release-playability-title', '--bench-startup-trace='+str(trace.resolve()),
                cwd=exe.parent, env=env, timeout=120, stdout=subprocess.DEVNULL,
                stderr=subprocess.STDOUT)
    except subprocess.SubprocessError as exc:
        raise ValueError(f'final title launch: {exc}; {title_evidence(trace, log)}') from exc
    marks = [line.split()[-1:] for line in trace.read_text('utf-8').splitlines()]
    if marks.count(['release.title_rendered'])!=1 or re.search(r'SCRIPT ERROR|Parse Error|(?:^|\n)\s*ERROR:', log.read_text('utf-8',errors='replace')):
        raise ValueError(f'final distributed ZIP did not render the startup menu cleanly; {title_evidence(trace, log)}')

def report(folder):
    try: return json.loads((folder/'report.json').read_text('utf-8'))
    except (OSError, ValueError): return {}

def verify(work):
    commit=os.environ['GITHUB_SHA']; cand=work/'candidate'; z=runtime_zip(cand)
    common=['--zip',z,'--manifest',cand/'windows-x64.json','--commit',commit]
    rc={}
    def run(tag, cmd):
        # Keep full raw diagnostics in this ephemeral filesystem. Only the fixed
        # fields in finish() and owner-encrypted evidence ever leave this runner.
        with (work/(tag+'.console')).open('wb') as logfile:
            try:
                rc[tag]=subprocess.run([str(s) for s in cmd], stdout=logfile,stderr=subprocess.STDOUT,timeout=1500).returncode
            except subprocess.TimeoutExpired:
                rc[tag]=124
        print('check',tag,'exit',rc[tag],flush=True)
    verify_py=[sys.executable,HERE/'release_check.py','check',*common]
    play_py=[sys.executable,HERE/'release_playability.py',*common]
    run('provenance',verify_py+['--out',work/'provenance','--old-dll',cand/'old.dll','--dynamic-controls','--native','defense','--timeout-min','6'])
    run('raven',play_py+['--mission','raven','--out',work/'raven'])
    run('ridge-standard',verify_py+['--out',work/'ridge-standard','--scenario',HERE.parent/'bench/scenarios/ridge_pass_day1.json','--native','assault','--expect-cpp','--timeout-min','6'])
    run('ridge',play_py+['--mission','ridge','--out',work/'ridge'])
    (work/'returncodes.json').write_text(json.dumps(rc),'utf-8')

def finish(work):
    sha_id = os.environ['GITHUB_SHA']; base = work/'candidate'
    release = runtime_zip(base); manifest = json.loads((base/'windows-x64.json').read_text('utf-8'))
    # status arguments are actual process return codes (not interpreted log messages).
    status = json.loads((work/'returncodes.json').read_text('utf-8-sig'))
    rpt = {tag:report(work/tag) for tag in ('provenance','raven','ridge','ridge-standard')}
    verified = []
    for tag in ('raven','ridge'):
        r = rpt[tag]
        if (status.get(tag)==0 and r.get('ok') is True and r.get('commit')==sha_id
            and r.get('mission')==tag and r.get('route')=='cpp' and r.get('native_ticks_at_terminal',0)>0):
            if tag=='ridge' and status.get('ridge-standard')!=0: continue
            verified.append(tag)
    audit = {'commit':sha_id, 'returncodes':status, 'native_scenarios':verified,
             'modes':{key:rpt[key].get('route','not_verified') for key in ('raven','ridge')},
             'terminal_native_ticks':{key:rpt[key].get('native_ticks_at_terminal',0) for key in ('raven','ridge')},
             'manual_control':'not verified by replay', 'title_from_final_zip':False}
    content = work/'owner-envelope.zip'
    if status.get('provenance')==0 and verified:
        distribution=work/'distribution'
        approved=[arg for tag in verified for arg in ('--accepted-mission',tag)]
        checked(sys.executable,HERE/'package_internal_beta.py','--candidate',release,
                '--manifest',base/'windows-x64.json','--reports',work,'--commit',sha_id,
                '--out',distribution,*approved)
        packed=list(distribution.glob('*.zip'))
        if len(packed)!=1: raise ValueError('expected exactly one final owner ZIP')
        finalzip=packed[0]
        unz=work/'final-unpacked'; unpack_exact(finalzip,unz,RUNTIME|DOCS)
        with zipfile.ZipFile(release) as src:
            for n in RUNTIME:
                with src.open(n) as f:
                    if hashlib.file_digest(f,'sha256').hexdigest()!=sha(unz/n): raise ValueError('distribution changed runtime bytes')
        try:
            test_final_title(unz/EXE, work/'final-title')
        except (OSError, ValueError, subprocess.SubprocessError) as exc:
            audit['final_title_error']=str(exc)
        else:
            audit.update(title_from_final_zip=True, archive=finalzip.name, archive_sha256=sha(finalzip))
    with zipfile.ZipFile(content,'x',compression=zipfile.ZIP_STORED) as z:
        if audit.get('archive'): z.write(work/'distribution'/audit['archive'], audit['archive'])
        z.writestr('status.json',json.dumps(audit,indent=2)+'\n')
        for k,r in rpt.items():
            if r: z.writestr('evidence/'+k+'.json',json.dumps(r,indent=2)+'\n')
        if audit.get('archive'): z.writestr('SHA256SUMS.txt',audit['archive_sha256']+'  '+audit['archive']+'\n')
    seal(content,work/'owner.cms',CERT)
    (work/'status.json').write_text(json.dumps(audit)+'\n','utf-8')
    with open(os.environ['GITHUB_STEP_SUMMARY'],'a',encoding='utf-8') as f:
        f.write('Private beta candidate: tests completed; detailed results are in the owner-encrypted envelope. No public download.\n')

def main():
    action=sys.argv[1]; work=Path(os.environ['RUNNER_TEMP']).resolve()/'bd-private'
    work.mkdir(parents=True,exist_ok=True)
    if action=='key': new_recipient(work/'ephemeral')
    elif action=='seal-candidate':
        receive('public', 'verify.crt', work/'verify.crt')
        transfer_in(Path(os.environ['RUNNER_TEMP'])/'candidate/release',work,work/'verify.crt')
    elif action=='open-candidate':
        receive('ciphertext','candidate.cms',work/'candidate.cms')
        transfer_out(work/'candidate.cms',work)
    elif action=='verify': verify(work)
    elif action=='finish': finish(work)
    elif action=='gate':
        result=json.loads((work/'status.json').read_text())
        if not result.get('archive') or len(result['native_scenarios'])!=2 or any(result['returncodes'].values()):
            raise SystemExit('Full two-mission gate not met; owner envelope is evidence, any included ZIP is limited.')
    else: raise ValueError('unknown action')

if __name__=='__main__': main()


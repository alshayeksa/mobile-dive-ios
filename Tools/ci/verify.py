"""verify.py MODE MobileDive.app - check the exact bundles that will be installed.

Prints no device IDs, names or profile bytes.
"""
import datetime,plistlib,subprocess,sys
from pathlib import Path
mode,app=sys.argv[1],Path(sys.argv[2])
base='ai.alshaye.mobiledive'
VPN='com.apple.developer.networking.networkextension'
bundles={app:base,app/'PlugIns/MobileDiveRoute.appex':base+'.route',app/'PlugIns/DiveControls.appex':base+'.Controls'}
assert set(app.rglob('*.appex'))==set(bundles)-{app},'unexpected extensions'
run=lambda *a:subprocess.check_output(a,stderr=subprocess.DEVNULL)
def covers(allowed,wanted):
    if isinstance(wanted,list):
        return isinstance(allowed,list) and all(any(covers(a,w) for a in allowed) for w in wanted)
    if isinstance(allowed,str) and allowed.endswith('*') and isinstance(wanted,str): return wanted.startswith(allowed[:-1])
    return allowed==wanted
lines=[]
devices=None
for path,identifier in bundles.items():
    info=plistlib.loads((path/'Info.plist').read_bytes())
    assert info['CFBundleIdentifier']==identifier,(path.name,info['CFBundleIdentifier'])
    assert b'arm64' in run('lipo','-archs',path/info['CFBundleExecutable'])
    if mode=='unsigned':
        lines.append(f'{identifier}: structure ok, unsigned'); continue
    run('codesign','--verify','--deep','--strict',path)
    ent=plistlib.loads(run('codesign','-d','--entitlements','-','--xml',path))
    profile=plistlib.loads(run('security','cms','-D','-i',path/'embedded.mobileprovision'))
    allowed=profile['Entitlements']
    for key,value in ent.items():
        assert key in allowed,f'{identifier}: {key} is not in the profile'
        assert covers(allowed[key],value),f'{identifier}: {key} differs from the profile'
    team=ent['com.apple.developer.team-identifier']
    assert ent['application-identifier'].endswith('.'+identifier) and team in profile['TeamIdentifier']
    # The leaf that signed the bundle must be one the profile lists.
    subprocess.run(['codesign','-d','--extract-certificates=build/leaf',path],check=True,stderr=subprocess.DEVNULL)
    assert Path('build/leaf0').read_bytes() in profile['DeveloperCertificates'],f'{identifier}: certificate not in profile'
    assert profile['ExpirationDate']>datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None),'profile expired'
    assert bool(ent.get('get-task-allow'))==(mode=='development')
    listed=set(profile.get('ProvisionedDevices',[]))
    assert not profile.get('ProvisionsAllDevices')
    assert bool(listed)==(mode!='testflight')
    assert devices in (None,listed),'profiles list different devices'
    devices=listed
    if path==app or identifier.endswith('.route'): assert ent.get(VPN)==['packet-tunnel-provider']
    if path==app:
        assert ent.get('com.apple.developer.background-tasks.continued-processing.inference') is True
        assert ent.get('com.apple.developer.kernel.increased-memory-limit') is True
    lines.append(f'{identifier}: signature, certificate and entitlements match the profile; '
                 f'{len(listed)} device(s); expires {profile["ExpirationDate"]:%Y-%m-%d}')
print('\n'.join(lines))
Path('build/verify.txt').write_text('\n'.join(lines)+'\n')

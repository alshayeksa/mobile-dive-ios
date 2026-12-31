"""ipa_info.py MobileDive.ipa - what an IPA says about itself, as JSON. Reads only."""
import datetime,json,plistlib,sys,zipfile
root='Payload/MobileDive.app/'
with zipfile.ZipFile(sys.argv[1]) as ipa:
    info=plistlib.loads(ipa.read(root+'Info.plist'))
    raw=ipa.read(root+'embedded.mobileprovision')
profile=plistlib.loads(raw[raw.index(b'<?xml'):raw.index(b'</plist>')+8])
now=datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
print(json.dumps(dict(bundle=info['CFBundleIdentifier'],version=info['CFBundleShortVersionString'],build=info['CFBundleVersion'],
    minimum=info['MinimumOSVersion'],devices=profile.get('ProvisionedDevices',[]),expired=profile['ExpirationDate']<now,
    expires=f"{profile['ExpirationDate']:%Y-%m-%d}",developer=bool(profile['Entitlements'].get('get-task-allow')))))

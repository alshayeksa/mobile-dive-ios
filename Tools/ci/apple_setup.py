"""One-time signing setup from Windows through the official App Store Connect API.

Creates only what is missing, and only for ai.alshaye.mobiledive. It has no DELETE and
no PATCH, so it cannot revoke a certificate or change another app. Certificates and
passwords go to GitHub over stdin. Nothing secret and no full device ID is printed.
"""
import argparse,base64,datetime,json,os,plistlib,secrets,subprocess,sys,time,urllib.error,urllib.parse,urllib.request
from pathlib import Path
from cryptography import x509
from cryptography.hazmat.primitives import hashes,serialization
from cryptography.hazmat.primitives.asymmetric import ec,rsa,utils
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import NameOID

BASE='ai.alshaye.mobiledive'
VPN='com.apple.developer.networking.networkextension'
INFERENCE='com.apple.developer.background-tasks.continued-processing.inference'
MEMORY='com.apple.developer.kernel.increased-memory-limit'
TARGETS={'APP':(BASE,'MobileDive'),'TUNNEL':(BASE+'.route','MobileDive Route'),'CONTROLS':(BASE+'.Controls','MobileDive Controls')}
NEEDED={'APP':(VPN,INFERENCE,MEMORY),'TUNNEL':(VPN,),'CONTROLS':()}
KINDS={'adhoc':('IOS_APP_ADHOC','IOS_','DISTRIBUTION'),'store':('IOS_APP_STORE','IOS_STORE_','DISTRIBUTION'),
       'development':('IOS_APP_DEVELOPMENT','IOS_DEV_','DEVELOPMENT')}

b64=lambda b:base64.urlsafe_b64encode(b).rstrip(b'=').decode()

class Failure(Exception): pass

class Api:
    def __init__(self,key,key_id,issuer):
        self.key,self.key_id,self.issuer=key,key_id,issuer
    def token(self):
        now=int(time.time())
        body='.'.join(b64(json.dumps(p).encode()) for p in (
            {'alg':'ES256','kid':self.key_id,'typ':'JWT'},
            {'iss':self.issuer,'iat':now,'exp':now+600,'aud':'appstoreconnect-v1'}))
        r,s=utils.decode_dss_signature(self.key.sign(body.encode(),ec.ECDSA(hashes.SHA256())))
        return body+'.'+b64(r.to_bytes(32,'big')+s.to_bytes(32,'big'))
    def call(self,method,path,body=None):
        assert method in ('GET','POST')
        request=urllib.request.Request('https://api.appstoreconnect.apple.com/v1/'+path,method=method,
            data=json.dumps(body).encode() if body else None,
            headers={'Authorization':'Bearer '+self.token(),'Content-Type':'application/json'})
        try:
            with urllib.request.urlopen(request,timeout=60) as reply: return json.load(reply)
        except urllib.error.HTTPError as error:
            try: text='; '.join(e.get('detail') or e.get('title','') for e in json.load(error)['errors'])
            except Exception: text='no details'
            raise Failure(f'Apple API {error.code} at {method} {path.split("?")[0]}: {text}') from None
    def get(self,path,**query):
        query['limit']=200
        return self.call('GET',path+'?'+urllib.parse.urlencode(query))['data']
    def post(self,kind,attributes,**links):
        data={'type':kind,'attributes':attributes}
        if links:
            data['relationships']={k:{'data':[{'type':t,'id':i} for t,i in v] if isinstance(v,list) else {'type':v[0],'id':v[1]}}
                                   for k,v in links.items()}
        return self.call('POST',kind,{'data':data})['data']

def entitlements(content):
    """The plist inside a profile's CMS envelope."""
    raw=base64.b64decode(content)
    return plistlib.loads(raw[raw.index(b'<?xml'):raw.index(b'</plist>')+8])

def certificate(api,kind,folder):
    """Reuse our own saved certificate or ask Apple for a new one. Never touches others."""
    store=folder/f'{kind.lower()}.json'
    live={c['attributes']['serialNumber'].lstrip('0').upper():c for c in api.get('certificates')}
    if store.is_file():
        saved=json.loads(store.read_text())
        if saved['serial'] in live:
            print(f'Certificate: reusing the {kind.lower()} certificate made for this project')
            return saved,live[saved['serial']]['id']
    key=rsa.generate_private_key(65537,2048)
    csr=x509.CertificateSigningRequestBuilder().subject_name(
        x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,'MobileDive CI')])).sign(key,hashes.SHA256())
    try:
        made=api.post('certificates',{'certificateType':kind,'csrContent':csr.public_bytes(serialization.Encoding.PEM).decode()})
    except Failure as error:
        raise Failure(f'{error}\nNo certificate was revoked. If the account is at its limit, use an existing .p12 instead '
                      'or decide yourself which one to retire.') from None
    cert=x509.load_der_x509_certificate(base64.b64decode(made['attributes']['certificateContent']))
    password=secrets.token_urlsafe(24)
    # macOS "security import" needs the older PKCS#12 algorithms.
    sealed=(serialization.PrivateFormat.PKCS12.encryption_builder().kdf_rounds(50000)
        .key_cert_algorithm(pkcs12.PBES.PBESv1SHA1And3KeyTripleDESCBC).hmac_hash(hashes.SHA1()).build(password.encode()))
    p12=pkcs12.serialize_key_and_certificates(b'MobileDive CI',key,cert,None,sealed)
    saved={'serial':f'{cert.serial_number:X}','p12':base64.b64encode(p12).decode(),'password':password}
    store.write_text(json.dumps(saved))
    print(f'Certificate: created a new {kind.lower()} certificate for this project')
    return saved,made['id']

def main():
    p=argparse.ArgumentParser()
    p.add_argument('--key',required=True,type=Path);p.add_argument('--key-id',required=True);p.add_argument('--issuer',required=True)
    p.add_argument('--team',required=True);p.add_argument('--udid',required=True);p.add_argument('--repo',required=True)
    p.add_argument('--kind',choices=KINDS,default='adhoc')
    a=p.parse_args()
    api=Api(serialization.load_pem_private_key(a.key.read_bytes(),None),a.key_id,a.issuer)
    folder=Path(os.environ['LOCALAPPDATA'])/'MobileDive'/'signing'
    folder.mkdir(parents=True,exist_ok=True)
    profile_type,prefix,cert_type=KINDS[a.kind]

    bundles={}
    for slot,(identifier,name) in TARGETS.items():
        found=[b for b in api.get('bundleIds',**{'filter[identifier]':identifier}) if b['attributes']['identifier']==identifier]
        bundle=found[0] if found else api.post('bundleIds',{'identifier':identifier,'name':name,'platform':'IOS'})
        bundles[slot]=bundle['id']
        print(f'App ID {identifier}: {"found" if found else "created"}')
        if VPN in NEEDED[slot]:
            have={c['attributes']['capabilityType'] for c in api.get(f'bundleIds/{bundle["id"]}/bundleIdCapabilities')}
            if 'NETWORK_EXTENSIONS' not in have:
                api.post('bundleIdCapabilities',{'capabilityType':'NETWORK_EXTENSIONS'},bundleId=('bundleIds',bundle['id']))
                print('  Network Extensions: enabled')

    devices=[]
    if a.kind!='store':
        same=[d for d in api.get('devices') if d['attributes']['udid'].upper()==a.udid.upper()]
        device=same[0] if same else api.post('devices',{'name':'Mobile Dive iPhone','platform':'IOS','udid':a.udid})
        if device['attributes'].get('status','ENABLED')=='DISABLED': raise Failure('This iPhone is disabled in the developer account.')
        devices=[('devices',device['id'])]
        print(f'Device ...{a.udid[-4:]}: {"already registered" if same else "registered"}')

    saved,cert_id=certificate(api,cert_type,folder)

    stamp=datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
    content={};lacking=[]
    for slot,(identifier,name) in TARGETS.items():
        links=dict(bundleId=('bundleIds',bundles[slot]),certificates=[('certificates',cert_id)])
        if devices: links['devices']=devices
        made=api.post('profiles',{'name':f'{name} {a.kind} {stamp}','profileType':profile_type},**links)
        content[slot]=made['attributes']['profileContent']
        given=entitlements(content[slot])['Entitlements']
        lacking+=[f'{identifier}: {need}' for need in NEEDED[slot] if need not in given]
    if lacking:
        print('\nThe profiles lack these entitlements:',*lacking,sep='\n  ')
        raise Failure('Turn them on for the App ID at developer.apple.com > Identifiers, then run this again. '
                      'No GitHub secret was changed.')
    print('Profiles: created, and every required entitlement is present')

    # Signed files sit in a public repository, so CI encrypts them with this. install-ios.ps1 reads it here.
    seal=folder/'artifact.key'
    if not seal.is_file(): seal.write_text(secrets.token_urlsafe(32))
    names={'APPLE_TEAM_ID':a.team,'ARTIFACT_PASSWORD':seal.read_text().strip(),'KEYCHAIN_PASSWORD':secrets.token_urlsafe(24),
           ('IOS_DEV_CERTIFICATE_BASE64' if a.kind=='development' else 'IOS_CERTIFICATE_BASE64'):saved['p12'],
           ('IOS_DEV_CERTIFICATE_PASSWORD' if a.kind=='development' else 'IOS_CERTIFICATE_PASSWORD'):saved['password'],
           **{f'{prefix}{slot}_PROFILE_BASE64':value for slot,value in content.items()}}
    if a.kind=='store':
        names.update(APP_STORE_CONNECT_KEY_ID=a.key_id,APP_STORE_CONNECT_ISSUER_ID=a.issuer,APP_STORE_CONNECT_PRIVATE_KEY=a.key.read_text())
    for name,value in names.items():
        subprocess.run(['gh','secret','set',name,'--repo',a.repo],input=value.encode(),check=True,stdout=subprocess.DEVNULL)
    print('GitHub secrets set:',', '.join(names))

if __name__=='__main__':
    try: main()
    except Failure as error: sys.exit(f'\nSTOPPED: {error}')

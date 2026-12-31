"""unseal.py FILE.enc OUTPUT - undo "openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -md sha256".

The password is the one setup-signing.ps1 saved on this computer. SHA256SUMS.txt covers the result.
"""
import hashlib,os,sys
from pathlib import Path
from cryptography.hazmat.primitives.ciphers import Cipher,algorithms,modes
def unseal(data,password):
    assert data[:8]==b'Salted__','not a sealed file'
    key=hashlib.pbkdf2_hmac('sha256',password.encode(),data[8:16],600000,48)
    plain=Cipher(algorithms.AES(key[:32]),modes.CBC(key[32:])).decryptor().update(data[16:])
    pad=plain[-1]
    if not 1<=pad<=16 or plain[-pad:]!=bytes([pad])*pad: sys.exit('Wrong password or damaged file')
    return plain[:-pad]
if __name__=='__main__':
    saved=Path(os.environ['LOCALAPPDATA'])/'MobileDive'/'signing'/'artifact.key'
    if not saved.is_file(): sys.exit('artifact.key is missing. Run setup-signing.ps1 on this computer.')
    Path(sys.argv[2]).write_bytes(unseal(Path(sys.argv[1]).read_bytes(),saved.read_text().strip()))

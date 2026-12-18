from pathlib import Path
import base64
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives import serialization as fmt
key=ec.generate_private_key(ec.SECP256R1())
out=Path.home()/"kltn-keys"
out.mkdir(exist_ok=True)
with (out/"webpush.pem").open("xb") as file:
    file.write(key.private_bytes(fmt.Encoding.PEM,fmt.PrivateFormat.PKCS8,fmt.NoEncryption()))
print("Private key path:",out/"webpush.pem")
print("Public key:",base64.b64encode(key.public_key().public_bytes(fmt.Encoding.X962,fmt.PublicFormat.UncompressedPoint)).decode())

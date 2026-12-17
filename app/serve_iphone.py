"""Serve only the compiled web bundle on the laptop's private LAN address."""
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import socket
import ipaddress
import sys

root = Path(__file__).resolve().parent
bundle = root / 'build' / 'web'
if not (bundle / 'index.html').is_file():
    sys.exit('Missing build/web. Run flutter build web --no-web-resources-cdn first.')

class Handler(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, '.wasm': 'application/wasm', '.js': 'application/javascript'}
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(bundle), **kwargs)
    def end_headers(self):
        self.send_header('Cache-Control', 'no-cache')
        super().end_headers()
    def list_directory(self, path):
        self.send_error(403)

with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
    try:
        sock.connect(('192.0.2.1', 80))
        ip = sock.getsockname()[0]
    except OSError:
        ip = socket.gethostbyname(socket.gethostname())
if not any(ipaddress.ip_address(ip) in ipaddress.ip_network(n) for n in ('10.0.0.0/8','172.16.0.0/12','192.168.0.0/16')):
    sys.exit('Connect the laptop to a private Wi-Fi network first.')
url = f'http://{ip}:8787/'
try:
    server = ThreadingHTTPServer((ip, 8787), Handler)
except OSError as error:
    print('Check whether the app is already running at', url)
    sys.exit(str(error))
print('Safari (same Wi-Fi):', url, flush=True)
sys.path.insert(0, str(root.parents[1] / '.qr-tools'))
try:
    import qrcode
    qrcode.make(url, box_size=8).save(root / 'iphone-qr.png')
    print('QR: iphone-qr.png')
except (ImportError, OSError):
    pass
print('Keep this window open. Ctrl+C to stop.', flush=True)
with server:
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass

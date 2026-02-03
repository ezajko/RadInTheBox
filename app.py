# Author: Ernedin Zajko <ezajko@root.ba>
# RADIUS Testing Web Interface

import os
import socket
import subprocess
import sys
import tempfile

from flask import Flask, render_template, request, jsonify
from flask_limiter import Limiter
from flask_limiter.util import get_remote_address

from config import Config, DemoConfig

app = Flask(__name__)

# --- CONFIGURATION ---
# Default to Docker DNS name 'radius-stack'
RADIUS_SERVER_ENV = os.environ.get("RADIUS_SERVER", "radius-stack")
RADIUS_SECRET_ENV = os.environ.get("RADIUS_SECRET", "testing123")
RADIUS_PORT_ENV = os.environ.get("RADIUS_PORT", "1812")

EAPOL_TEST_PATH = "eapol_test"

limiter = Limiter(
    get_remote_address,
    app=app,
    default_limits=["200 per day"],
    storage_uri="memory://",
)

def run_eapol_test(config_data, files=None):
    eap_type = config_data.get('eap_type', 'PEAP')
    username = config_data.get('username', 'anonymous')

    # Start building config
    lines = []
    lines.append("network={")
    lines.append("    ssid=\"test\"")
    lines.append("    key_mgmt=WPA-EAP")
    lines.append(f"    eap={eap_type}")
    lines.append(f"    identity=\"{username}\"")

    if eap_type == 'TLS':
        if files:
            if 'ca_cert' in files:
                lines.append(f"    ca_cert=\"{files['ca_cert']}\"")
            if 'client_cert' in files:
                lines.append(f"    client_cert=\"{files['client_cert']}\"")
            if 'private_key' in files:
                lines.append(f"    private_key=\"{files['private_key']}\"")

        pk_pass = config_data.get('private_key_passwd')
        if pk_pass:
            lines.append(f"    private_key_passwd=\"{pk_pass}\"")

    else:
        password = config_data.get("password", "")
        lines.append(f"    password=\"{password}\"")
        
        # Use the CA certificate from the RADIUS server
        lines.append("    ca_cert=\"/etc/ssl/certs/radius-ca.pem\"")

        phase2 = config_data.get('phase2')
        if phase2:
             lines.append(f"    phase2=\"{phase2}\"")

        anon_id = config_data.get('anonymous_identity')
        if anon_id:
            lines.append(f"    anonymous_identity=\"{anon_id}\"")

    lines.append("}")
    config_content = "\n".join(lines)

    with tempfile.NamedTemporaryFile(mode='w', delete=False) as tmp:
        tmp.write(config_content)
        tmp_path = tmp.name

    try:
        # eapol_test has issues with DNS names, resolve to IP
        radius_server = config_data.get('radius_server', RADIUS_SERVER_ENV)
        try:
            # Resolve hostname to IP address
            radius_ip = socket.gethostbyname(radius_server)
        except socket.gaierror:
            # If resolution fails, use the value as-is (might be IP already)
            radius_ip = radius_server
        
        cmd = [
            EAPOL_TEST_PATH,
            "-c", tmp_path,
            "-a", radius_ip,
            "-s", config_data.get('radius_secret', RADIUS_SECRET_ENV),
            "-p", config_data.get('radius_port', RADIUS_PORT_ENV)
        ]

        print(f"Running: {' '.join(cmd)}", file=sys.stderr)
        process = subprocess.run(cmd, capture_output=True, text=True, timeout=15)

        full_log = process.stdout
        if process.stderr:
            full_log += "\n--- STDERR ---\n" + process.stderr

        success = "SUCCESS" in full_log
        msg = f"Success! Verified via {eap_type}." if success else "Authentication Failed."
        return success, msg, full_log

    except subprocess.TimeoutExpired:
        return False, "Timeout", "Radius server not reachable."
    except Exception as e:
        return False, "Error", str(e)
    finally:
        if os.path.exists(tmp_path):
            os.remove(tmp_path)

@app.route('/api/config')
def get_config():
    """Return UI configuration based on mode"""
    return jsonify(Config.to_dict())

@app.route('/api/demo-users')
def get_demo_users():
    """Return demo users (demo mode only)"""
    if not Config.is_demo_mode():
        return jsonify({'error': 'Not available in production mode'}), 403
    
    demo_config = DemoConfig.load()
    if demo_config:
        return jsonify(demo_config)
    else:
        return jsonify({'test_users': []})

@app.route('/', methods=['GET', 'POST'])
def index():
    result = None

    if request.method == 'POST':
        files_map = {}
        temp_files = []
        try:
            # Handle file uploads if any
            for k in ['ca_cert', 'client_cert', 'private_key']:
                f = request.files.get(k)
                if f and f.filename:
                    fd, path = tempfile.mkstemp()
                    os.close(fd)
                    with open(path, 'wb') as tf:
                        f.save(tf)
                    files_map[k] = path
                    temp_files.append(path)

            data = {
                'eap_type': request.form.get('eap_type'),
                'username': request.form.get('username'),
                'password': request.form.get('password'),
                'private_key_passwd': request.form.get('private_key_passwd'),
                'radius_server': request.form.get('radius_server') or RADIUS_SERVER_ENV,
                'radius_port': request.form.get('radius_port') or RADIUS_PORT_ENV,
                'radius_secret': request.form.get('radius_secret') or RADIUS_SECRET_ENV,
                'phase2': request.form.get('phase2'),
                'anonymous_identity': request.form.get('anonymous_identity')
            }

            success, message, logs = run_eapol_test(data, files_map)
            result = {"success": success, "message": message, "status": "success" if success else "danger", "logs": logs}

        finally:
            # Cleanup temp files
            for p in temp_files:
                if os.path.exists(p): os.remove(p)

    return render_template('index.html', result=result,
                           defaults={'server': Config.RADIUS_SERVER, 'port': Config.RADIUS_PORT, 'secret': Config.RADIUS_SECRET},
                           config=Config.to_dict())

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000)

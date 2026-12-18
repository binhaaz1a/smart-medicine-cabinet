"""Read local configuration without replacing explicit environment variables."""
import os
from pathlib import Path
from dotenv import load_dotenv

LOCAL_KEYS = Path(__file__).resolve().parents[2] / 'firebase-secrets'

def load_config():
    load_dotenv(Path(__file__).with_name('.env'))
    if not os.getenv('GOOGLE_APPLICATION_CREDENTIALS') and (LOCAL_KEYS/'serviceAccountKey.json').is_file():
        os.environ['GOOGLE_APPLICATION_CREDENTIALS'] = str(LOCAL_KEYS/'serviceAccountKey.json')

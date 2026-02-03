# Configuration Management for RADIUS Tester
# Author: Ernedin Zajko <ezajko@root.ba>

import os
import json

class Config:
    """Main configuration class"""
    
    # Mode: 'demo' or 'production'
    MODE = os.getenv('TESTER_MODE', 'demo')
    
    # RADIUS Server settings
    RADIUS_SERVER = os.getenv('RADIUS_SERVER', 'radius-stack')
    RADIUS_PORT = int(os.getenv('RADIUS_PORT', '1812'))
    RADIUS_SECRET = os.getenv('RADIUS_SECRET', 'testing123')
    
    # UI Behavior
    SHOW_LOGS = os.getenv('HIDE_LOGS', 'false').lower() != 'true'
    SHOW_CONNECTION_TAB = os.getenv('SHOW_CONNECTION_TAB', str(MODE == 'demo')).lower() == 'true'
    ALLOWED_EAP_METHODS = os.getenv('ALLOWED_EAP_METHODS', 'PEAP,TTLS,TLS').split(',')
    APP_TITLE = os.getenv('APP_TITLE', 'RADIUS Lab & Tester' if MODE == 'demo' else 'Credential Validator')
    BUTTON_TEXT = os.getenv('BUTTON_TEXT', 'Run Test' if MODE == 'demo' else 'Validate Credentials')
    
    # Demo mode specific
    DEMO_CONFIG_FILE = 'demo-config.json'
    DEMO_CERTS_DIR = '/app/demo-certs'
    
    @classmethod
    def is_demo_mode(cls):
        """Check if running in demo mode"""
        return cls.MODE == 'demo'
    
    @classmethod
    def to_dict(cls):
        """Convert config to dictionary for API responses"""
        return {
            'mode': cls.MODE,
            'app_title': cls.APP_TITLE,
            'button_text': cls.BUTTON_TEXT,
            'show_logs': cls.SHOW_LOGS,
            'show_connection_tab': cls.SHOW_CONNECTION_TAB,
            'allowed_eap_methods': cls.ALLOWED_EAP_METHODS
        }


class DemoConfig:
    """Demo mode configuration loader"""
    
    @staticmethod
    def load():
        """Load demo configuration (only in demo mode)"""
        if not Config.is_demo_mode():
            return None
        
        try:
            with open(Config.DEMO_CONFIG_FILE) as f:
                return json.load(f)
        except FileNotFoundError:
            return None
        except json.JSONDecodeError:
            return None

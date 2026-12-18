import os
from dotenv import load_dotenv
load_dotenv()
import time
import paho.mqtt.client as mqtt

def on_connect(client, userdata, flags, reason_code, properties):
    print("Trạng thái kết nối:", reason_code)
    if not reason_code.is_failure:
        client.subscribe("medcab/test/#", qos=1)
        client.publish("medcab/test/hello", '{"hello": 1}', qos=1)

def on_message(client, userdata, msg):
    print("Nhận được:", msg.topic, msg.payload.decode())

c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
c.username_pw_set(os.environ['MQTT_USER'], os.environ['MQTT_PASS'])
c.on_connect = on_connect
c.on_message = on_message
c.connect(os.getenv('MQTT_HOST','localhost'), int(os.getenv('MQTT_PORT','1883')))
c.loop_start()
time.sleep(3)
c.loop_stop()
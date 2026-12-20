import json
from pathlib import Path
import sys
import types
import unittest
from datetime import datetime, timedelta, timezone

HERE = Path(__file__).resolve().parent


class FakeEC2:
    def __init__(self): self.state, self.started, self.calls = 'stopped', None, []
    def describe_instances(self, InstanceIds):
        item = {'State': {'Name': self.state}}
        if self.started: item['LaunchTime'] = self.started
        return {'Reservations': [{'Instances': [item]}]}
    def start_instances(self, InstanceIds): self.calls.append('start')
    def stop_instances(self, InstanceIds): self.calls.append('stop')


class FakeSecrets:
    def get_secret_value(self, SecretId): return {'SecretString': 'secret-token\n'}


class PowerTest(unittest.TestCase):
    def setUp(self):
        self.ec2 = FakeEC2()
        boto3 = types.ModuleType('boto3')
        boto3.client = lambda name: self.ec2 if name == 'ec2' else FakeSecrets()
        sys.modules['boto3'] = boto3
        import os
        os.environ.update(INSTANCE_ID='i-1', TOKEN_SECRET='s', MAX_HOURS='4')
        sys.path.insert(0, str(HERE))
        sys.modules.pop('power', None)
        import power
        self.power = power

    def call(self, action, token='secret-token', method='POST'):
        event = {'requestContext': {'http': {'method': method}},
                 'headers': {'Authorization': 'Bearer ' + token}, 'body': json.dumps({'action': action})}
        result = self.power.handler(event, None)
        return result['statusCode'], json.loads(result['body'])

    def test_rejects_wrong_token_and_get(self):
        self.assertEqual(self.call('start', token='nope')[0], 401)
        self.assertEqual(self.call('start', method='GET')[0], 405)
        self.assertEqual(self.ec2.calls, [])

    def test_start_only_when_stopped(self):
        self.assertEqual(self.call('start'), (200, {'state': 'pending', 'running_hours': None, 'max_hours': 4.0}))
        self.ec2.state, self.ec2.started = 'running', datetime.now(timezone.utc)
        self.call('start')
        self.assertEqual(self.ec2.calls, ['start'])

    def test_stop_and_unknown(self):
        self.ec2.state = 'running'
        self.assertEqual(self.call('stop')[1]['state'], 'stopping')
        self.assertEqual(self.call('reboot')[0], 400)

    def test_guard_stops_after_max_hours(self):
        self.ec2.state = 'running'
        self.ec2.started = datetime.now(timezone.utc) - timedelta(hours=1)
        self.power.handler({'guard': True}, None)
        self.assertEqual(self.ec2.calls, [])
        self.ec2.started = datetime.now(timezone.utc) - timedelta(hours=4, minutes=1)
        self.power.handler({'guard': True}, None)
        self.assertEqual(self.ec2.calls, ['stop'])

    def test_template_embeds_current_code(self):
        sys.path.insert(0, str(HERE))
        from build_template import build
        self.assertEqual((HERE / 'saykey-gpu.yaml').read_text(), build())


if __name__ == '__main__': unittest.main()

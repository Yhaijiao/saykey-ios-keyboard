"""SayKey AWS power switch: start, stop or report the one GPU instance.

Runs as a Lambda behind a Function URL. The phone sends only a bearer token;
it never holds AWS keys. The same function, called by a schedule, enforces a
hard cap on how long the instance may stay on. No audio or text passes here.
"""
import hmac
import json
import os
from datetime import datetime, timezone

import boto3

EC2 = boto3.client('ec2')
SECRETS = boto3.client('secretsmanager')
INSTANCE = os.environ['INSTANCE_ID']
MAX_HOURS = float(os.environ.get('MAX_HOURS', '4'))
_token = None


def token():
    global _token
    if _token is None:
        _token = SECRETS.get_secret_value(SecretId=os.environ['TOKEN_SECRET'])['SecretString'].strip()
    return _token


def describe():
    item = EC2.describe_instances(InstanceIds=[INSTANCE])['Reservations'][0]['Instances'][0]
    state = item['State']['Name']
    started = item.get('LaunchTime')
    hours = None
    if state == 'running' and started:
        hours = round((datetime.now(timezone.utc) - started).total_seconds() / 3600, 2)
    return {'state': state, 'running_hours': hours, 'max_hours': MAX_HOURS}


def guard():
    status = describe()
    if status['running_hours'] is not None and status['running_hours'] >= MAX_HOURS:
        EC2.stop_instances(InstanceIds=[INSTANCE])
        status = dict(status, state='stopping', stopped_by='max_hours')
    print(json.dumps({'guard': status}))
    return status


def reply(code, body):
    return {'statusCode': code, 'headers': {'Content-Type': 'application/json', 'Cache-Control': 'no-store'},
            'body': json.dumps(body)}


def handler(event, context):
    if event.get('source') == 'aws.events' or event.get('guard'):
        return guard()
    if event.get('requestContext', {}).get('http', {}).get('method') != 'POST':
        return reply(405, {'error': 'POST only'})
    headers = {k.lower(): v for k, v in (event.get('headers') or {}).items()}
    supplied = headers.get('authorization', '')
    if not supplied.startswith('Bearer ') or not hmac.compare_digest(supplied[7:].strip().encode(), token().encode()):
        return reply(401, {'error': 'Unauthorized'})
    try:
        body = event.get('body') or '{}'
        if event.get('isBase64Encoded'):
            import base64
            body = base64.b64decode(body).decode()
        action = json.loads(body).get('action', 'status')
    except (ValueError, AttributeError):
        return reply(400, {'error': 'Bad JSON'})
    if action == 'start':
        status = describe()
        if status['state'] == 'stopped':
            EC2.start_instances(InstanceIds=[INSTANCE])
            status['state'] = 'pending'
        return reply(200, status)
    if action == 'stop':
        status = describe()
        if status['state'] in ('pending', 'running'):
            EC2.stop_instances(InstanceIds=[INSTANCE])
            status['state'] = 'stopping'
        return reply(200, status)
    if action == 'status':
        return reply(200, describe())
    return reply(400, {'error': 'Unknown action'})

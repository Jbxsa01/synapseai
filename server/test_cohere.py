import os
import requests

print('COHERE_API_KEY present in env:', bool(os.environ.get('COHERE_API_KEY')))
key = os.environ.get('COHERE_API_KEY')
if not key:
    print('No COHERE_API_KEY set in environment')
    raise SystemExit(1)

headers = {
    'Authorization': f'Bearer {key}',
    'Content-Type': 'application/json'
}
payload = {
    'model': 'command-xlarge',
    'prompt': 'Say hello from Cohere test prompt.',
    'max_tokens': 64,
    'temperature': 0.2
}
try:
    res = requests.post('https://api.cohere.ai/v1/generate', json=payload, headers=headers, timeout=15)
    print('status', res.status_code)
    print(res.text)
except Exception as e:
    print('request failed:', e)

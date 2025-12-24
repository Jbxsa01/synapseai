from google import genai
import os

print('GEMINI_API_KEY present in env:', bool(os.environ.get('GEMINI_API_KEY')))
client = genai.Client()
try:
    resp = client.models.generate_content(
        model="gemini-2.5-flash",
        contents="Say hello from a quick test prompt."
    )
    print('RESPONSE TEXT:\n', getattr(resp, 'text', str(resp)))
except Exception as e:
    print('ERROR calling Gemini:', e)
    # If API returns structured error, display
    try:
        import json
        print('Exception repr:', repr(e))
    except Exception:
        pass

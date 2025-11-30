from flask import Flask, request, jsonify
from flask_cors import CORS
import os
from dotenv import load_dotenv

app = Flask(__name__)
CORS(app)

load_dotenv()  # charge .env si présent
GEMINI_KEY = os.environ.get('GEMINI_API_KEY')

# try to import genai, otherwise fallback to test mode
try:
    import genai
    GENAI_AVAILABLE = True
    client = genai.Client() if GEMINI_KEY else None
except Exception:
    GENAI_AVAILABLE = False
    client = None

@app.route('/generate', methods=['POST'])
def generate():
    data = request.get_json() or {}
    prompt = data.get('prompt', '')
    if not prompt:
        return jsonify({'error': 'No prompt provided'}), 400

    if GENAI_AVAILABLE and GEMINI_KEY and client is not None:
        try:
            resp = client.models.generate_content(model='gemini-2.5-flash', contents=prompt)
            text = getattr(resp, 'text', str(resp))
            return jsonify({'text': text})
        except Exception as e:
            return jsonify({'error': f'GenAI call failed: {e}'}), 500

    # Fallback for testing (no genai / no key)
    return jsonify({'text': f"Réponse factice pour: {prompt}"}), 200

if __name__ == '__main__':
    print("GEMINI_API_KEY present:", bool(GEMINI_KEY))
    print("genai package available:", GENAI_AVAILABLE)
    app.run(host='0.0.0.0', port=5000, debug=True)
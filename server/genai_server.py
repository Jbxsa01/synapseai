from flask import Flask, request, jsonify
from flask_cors import CORS
import os
from dotenv import load_dotenv
import io
import re
from flask import Flask, request, jsonify
from flask_cors import CORS
import os
from dotenv import load_dotenv
import io
import tempfile
import traceback
import time
from werkzeug.utils import secure_filename

app = Flask(__name__)
CORS(app)

load_dotenv()  # load .env if present
COHERE_KEY = os.environ.get('COHERE_API_KEY')

# Cohere availability flag
COHERE_AVAILABLE = bool(COHERE_KEY)


@app.route('/upload', methods=['POST'])
def upload_file():
    try:
        print('--- /upload called ---')
        print('Headers:', dict(request.headers))
        print('Form keys:', request.form.keys())
        print('Files keys:', request.files.keys())

        if 'file' not in request.files:
            print('No file field in request.files')
            return jsonify({'error': 'No file part'}), 400

        f = request.files['file']
        filename = (f.filename or '').lower()
        print('Uploaded filename:', filename)

        data = f.read()
        print('Uploaded data length:', len(data))

        # Save a copy of the raw uploaded file for offline inspection
        try:
            uploads_dir = os.path.join(os.path.dirname(__file__), 'uploads')
            os.makedirs(uploads_dir, exist_ok=True)
            safe_name = secure_filename(f.filename or f'upload_{int(time.time())}')
            saved_path = os.path.join(uploads_dir, f"{int(time.time())}_{safe_name}")
            with open(saved_path, 'wb') as out_f:
                out_f.write(data)
            print('Saved uploaded file to:', saved_path)
        except Exception:
            print('Failed to save uploaded file copy:', traceback.format_exc())

        text = ''
        if filename.endswith('.pdf'):
            try:
                from PyPDF2 import PdfReader
                reader = PdfReader(io.BytesIO(data))
                for p in reader.pages:
                    t = p.extract_text() or ''
                    text += t + '\n'
            except Exception:
                print('PDF parsing failed:', traceback.format_exc())
                text = ''
        elif filename.endswith('.pptx'):
            try:
                from pptx import Presentation
                with tempfile.NamedTemporaryFile(delete=False, suffix='.pptx') as tmp:
                    tmp.write(data)
                    tmp.flush()
                    tmp_path = tmp.name
                print('Saved pptx to temp path:', tmp_path)
                prs = Presentation(tmp_path)
                for slide in prs.slides:
                    for shape in slide.shapes:
                        if hasattr(shape, 'text'):
                            text += (shape.text or '') + '\n'
            except Exception:
                print('PPTX parsing failed:', traceback.format_exc())
                text = ''
        else:
            try:
                text = data.decode('utf-8', errors='ignore')
            except Exception:
                print('Text decode failed:', traceback.format_exc())
                text = ''

        print('Extracted text length:', len(text))
        # limit the returned text size for safety
        return jsonify({'text': text}), 200
    except Exception as e:
        print('Unhandled exception in /upload:', traceback.format_exc())
        return jsonify({'error': f'Upload processing failed: {e}'}), 500


@app.route('/ping', methods=['GET'])
def ping():
    return jsonify({'ok': True}), 200


@app.route('/generate', methods=['POST'])
def generate():
    data = request.get_json() or {}
    prompt = data.get('prompt', '')
    if not prompt:
        return jsonify({'error': 'No prompt provided'}), 400

    # Use Cohere Chat API when COHERE_API_KEY is present
    if COHERE_AVAILABLE and COHERE_KEY:
        try:
            try:
                import cohere
            except Exception:
                cohere = None

            if cohere is None:
                return jsonify({'error': 'Cohere client not installed'}), 500

            try:
                co = cohere.ClientV2(api_key=COHERE_KEY)
            except TypeError:
                co = cohere.ClientV2()

            print('Calling Cohere Chat API with prompt length:', len(prompt))
            resp = co.chat(
                model='command-a-03-2025',
                messages=[{'role': 'user', 'content': prompt}],
            )

            # Robust extraction: try to_dict traversal, recursive search, then regex fallback
            def extract_text_from_response(r):
                # try to convert to dict
                j = None
                try:
                    j = r.to_dict() if hasattr(r, 'to_dict') else None
                except Exception:
                    j = None

                texts = []

                def recurse(o):
                    if isinstance(o, dict):
                        for k, v in o.items():
                            if k == 'text' and isinstance(v, str):
                                texts.append(v)
                            else:
                                recurse(v)
                    elif isinstance(o, list):
                        for it in o:
                            recurse(it)

                if j is not None:
                    try:
                        recurse(j)
                    except Exception:
                        pass

                if texts:
                    return '\n'.join(texts)

                # regex fallback on string repr (support single or double quotes)
                s = str(r)
                m = re.findall(r"text='([^']+)'", s)
                if not m:
                    m = re.findall(r'text=\"([^\"]+)\"', s)
                if m:
                    return ' '.join(m)

                return None

            text = extract_text_from_response(resp)
            if not text:
                text = str(resp)

            print('Cohere response preview:', (text or '')[:400])
            return jsonify({'text': text}), 200
        except Exception as e:
            print('Cohere call failed:', traceback.format_exc())
            return jsonify({'error': f'Cohere chat call failed: {e}'}), 500

    # If Cohere is not configured, return a clear error to the client
    return jsonify({'error': 'COHERE_API_KEY not configured on server'}), 503


if __name__ == '__main__':
    print('COHERE_API_KEY present:', bool(COHERE_KEY))
    app.run(host='0.0.0.0', port=5000, debug=True)
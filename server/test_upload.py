from pptx import Presentation
import requests
import tempfile

# create simple pptx
prs = Presentation()
slide_layout = prs.slide_layouts[1]
slide = prs.slides.add_slide(slide_layout)
title = slide.shapes.title
body = slide.shapes.placeholders[1]
title.text = "Test PPTX"
body.text = "This is a sample slide text used for extraction test."

with tempfile.NamedTemporaryFile(suffix='.pptx', delete=False) as tmp:
    prs.save(tmp.name)
    tmp_path = tmp.name

print('Created pptx at', tmp_path)

url = 'http://127.0.0.1:5000/upload'
files = {'file': open(tmp_path, 'rb')}
try:
    r = requests.post(url, files=files, timeout=20)
    print('status', r.status_code)
    print(r.text)
except Exception as e:
    print('request failed', e)

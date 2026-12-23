import json
from collections import Counter

import httpx


def summarize(session):
    rows = session['readings']
    valid = [row for row in rows if row['finger_contact'] and row['handler_status'] != 'NO_CONTACT']

    def average(key):
        values = [row[key] for row in valid if row[key] > 0]
        return round(sum(values) / len(values), 1) if values else None

    return {
        'source': session['source'], 'model_status': session['model_status'],
        'reading_count': len(rows), 'contact_readings': len(valid),
        'mean_bpm': average('bpm'), 'mean_spo2': average('spo2'),
        'mean_breath_hum': round(sum(row['breath_hum'] for row in rows) / len(rows), 1) if rows else None,
        'handler_counts': dict(Counter(row['handler_status'] for row in rows)),
        'prediction_counts': dict(Counter(row['ai_prediction'] for row in rows if row['ai_prediction'])),
    }


async def gemini_answer(settings, session, intent):
    summary = summarize(session)
    instruction = (
        'Anda asisten wellness AURA-Sense. Jawab singkat dalam Bahasa Indonesia berdasarkan '
        'ringkasan agregat yang diberikan. Nyatakan data simulasi dan model demo jika sesuai. '
        'Jangan mengarang angka, mengklaim diagnosis, atau memberi perintah aktuator. '
        'Gunakan bahasa yang tenang dan tidak menghakimi.'
    )
    request = {
        'systemInstruction': {'parts': [{'text': instruction}]},
        'contents': [{'role': 'user', 'parts': [{
            'text': json.dumps({'intent': intent, 'session_summary': summary})
        }]}],
    }
    url = f'https://generativelanguage.googleapis.com/v1beta/models/{settings.gemini_model}:generateContent'
    async with httpx.AsyncClient(timeout=12, follow_redirects=False) as client:
        response = await client.post(url, headers={'x-goog-api-key': settings.gemini_key}, json=request)
        response.raise_for_status()
        result = response.json()
    parts = result.get('candidates', [{}])[0].get('content', {}).get('parts', [])
    answer = ''.join(part.get('text', '') for part in parts if not part.get('thought', False)).strip()
    if not answer:
        raise ValueError('Empty Gemini response')
    return answer

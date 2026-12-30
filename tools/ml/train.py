"""Train the refund models and export them for the Flutter app.

    python tools/ml/train.py

Outputs
  assets/ml/refund_model.json          model weights bundled into the app
  test/fixtures/ml_parity.json         Python reference outputs, checked by Dart tests

Needs only numpy. Real labelled messages in tools/ml/data/real_samples.jsonl
(one JSON object per line: text, is_refund, amount, order) are added to the
training set automatically; amount/order may be null.
"""
import json
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import features as F  # noqa: E402
import generate_data as G  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
MODEL_OUT = os.path.join(ROOT, 'assets', 'ml', 'refund_model.json')
PARITY_OUT = os.path.join(ROOT, 'test', 'fixtures', 'ml_parity.json')
LEXICON = os.path.join(os.path.dirname(__file__), 'lexicon.json')
REAL = os.path.join(os.path.dirname(__file__), 'data', 'real_samples.jsonl')

DOC_THRESHOLD = 0.5
CAND_THRESHOLD = 0.5


# ── training ─────────────────────────────────────────────────────────────────
def train_logreg(samples, epochs=14, lr=0.5, l2=1e-4, normalise=False, seed=0):
    """samples: list of (index_list, label). Adagrad logistic regression."""
    rng = np.random.RandomState(seed)
    w = np.zeros(F.DIM)
    g2 = np.full(F.DIM, 1e-6)
    b, gb = 0.0, 1e-6
    order = np.arange(len(samples))
    for _ in range(epochs):
        rng.shuffle(order)
        for k in order:
            idx, y = samples[k]
            if not idx:
                continue
            idx = np.asarray(idx)
            val = 1.0 / np.sqrt(len(idx)) if normalise else 1.0
            p = F.sigmoid(b + val * w[idx].sum())
            g = p - y
            grad = g * val + l2 * w[idx]
            g2[idx] += grad * grad
            w[idx] -= lr * grad / np.sqrt(g2[idx])
            gb += g * g
            b -= lr * g / np.sqrt(gb)
    nz = np.nonzero(np.abs(w) > 1e-4)[0]
    return {'bias': round(float(b), 5),
            'w': {str(int(i)): round(float(w[i]), 4) for i in nz}}


def build(data, lex):
    doc, amt, order = [], [], []
    for d in data:
        text = d['text']
        doc.append((F.doc_features(text, lex), 1 if d['is_refund'] else 0))
        if not d['is_refund']:
            continue
        cands = F.amount_candidates(text)
        if d.get('amount') is not None:
            for i, c in enumerate(cands):
                amt.append((F.amount_features(text, cands, i),
                            1 if abs(c['value'] - d['amount']) < 0.005 else 0))
        if d.get('order'):
            oc = F.order_candidates(text, cands)
            for i, c in enumerate(oc):
                order.append((F.order_features(text, oc, i),
                              1 if c['text'] == d['order'] else 0))
    return doc, amt, order


def load_real():
    out = []
    if os.path.exists(REAL):
        with open(REAL, encoding='utf-8') as f:
            for line in f:
                line = line.strip()
                if line:
                    out.append(json.loads(line))
    return out


# ── inference (mirrors Dart) ─────────────────────────────────────────────────
def predict(model, text):
    p = F.score(model['doc'], F.doc_features(text, model.get('lexicon')), normalise=True)
    cands = F.amount_candidates(text)
    best_amt, best_s = None, 0.0
    for i, c in enumerate(cands):
        s = F.score(model['amount'], F.amount_features(text, cands, i))
        if s > best_s:
            best_amt, best_s = c, s
    amount = best_amt if best_s >= CAND_THRESHOLD else None
    oc = F.order_candidates(text, cands)
    best_o, best_os = None, 0.0
    for i, c in enumerate(oc):
        s = F.score(model['order'], F.order_features(text, oc, i))
        if s > best_os:
            best_o, best_os = c, s
    order = best_o['text'] if best_os >= CAND_THRESHOLD else None
    return {'p_refund': p, 'amount': amount, 'order': order}


# ── baseline: faithful port of the current Dart regex parser ────────────────
_KW = ['refund', 'refunded', 'refunding', 'reimbursement', 'return processed',
       'money back', 'credited back', 'credit to your', 'refund of',
       'refund has been', 'refund initiated', 'refund processed',
       'refund confirmation', 'refund request approved']
_OLD_AMT = re.compile(r'(\$|Rs\.?\s*|INR\s*|₹\s*|€\s*|£\s*|¥\s*)(\d+(?:,\d{3})*(?:\.\d{2})?)', re.I)
_OLD_ORD = re.compile(r'(?:order|ref|reference|confirmation)\s*#?\s*(\d{4,})', re.I)


def baseline(text):
    low = text.lower()
    m = _OLD_AMT.search(text)
    o = _OLD_ORD.search(text)
    return {'is_refund': any(k in low for k in _KW),
            'amount': float(m.group(2).replace(',', '')) if m else None,
            'order': o.group(1) if o else None}


def evaluate(model, data, label):
    tp = {'base': 0, 'ml': 0, 'hyb': 0}
    fp = dict(tp)
    fn = dict(tp)
    amt_ok = dict(tp)
    ord_ok = dict(tp)
    n_pos = n_ord = 0
    for d in data:
        b = baseline(d['text'])
        m = predict(model, d['text'])
        ml_ref = m['p_refund'] >= DOC_THRESHOLD
        # what the app does: ML confident -> accept; keyword hit AND p>=0.25 -> accept
        hyb_ref = ml_ref or (b['is_refund'] and m['p_refund'] >= 0.35)
        preds = {'base': b['is_refund'], 'ml': ml_ref, 'hyb': hyb_ref}
        for k, v in preds.items():
            if d['is_refund'] and v:
                tp[k] += 1
            elif d['is_refund']:
                fn[k] += 1
            elif v:
                fp[k] += 1
        if d['is_refund']:
            n_pos += 1
            ml_amt = m['amount']['value'] if m['amount'] else b['amount']
            ml_ord = m['order'] if m['order'] else b['order']
            for k, a in (('base', b['amount']), ('ml', ml_amt), ('hyb', ml_amt)):
                if a is not None and abs(a - d['amount']) < 0.005:
                    amt_ok[k] += 1
            if d.get('order'):
                for k, o in (('base', b['order']), ('ml', ml_ord), ('hyb', ml_ord)):
                    if o == d['order']:
                        ord_ok[k] += 1
        if d['is_refund'] and d.get('order'):
            n_ord += 1
    print('\n== %s (%d messages, %d refunds) ==' % (label, len(data), n_pos))
    print('%-14s %9s %9s %9s %12s %12s' % ('', 'precision', 'recall', 'F1', 'amount acc', 'order-id acc'))
    for k, name in (('base', 'regex (old)'), ('ml', 'ML'), ('hyb', 'ML + keyword')):
        p = tp[k] / max(1, tp[k] + fp[k])
        r = tp[k] / max(1, tp[k] + fn[k])
        f1 = 2 * p * r / max(1e-9, p + r)
        print('%-14s %9.3f %9.3f %9.3f %12.3f %12.3f' % (
            name, p, r, f1, amt_ok[k] / max(1, n_pos), ord_ok[k] / max(1, n_ord)))


# ── parity fixture for the Dart tests ────────────────────────────────────────
PARITY_TEXTS = [
    "Refund of Rs 499 for your Amazon order 402-1234567-8901234 has been initiated.",
    "Your refund of ₹1,29,999.00 for order OD123456789012 is processed. Order total was ₹1,35,000.",
    "Transaction reversal: Rs.2,500/- reversed to a/c XX1234 on 12-05-2024. Ref RFD1234567. Avl Bal Rs 10,540.00",
    "$34.99 has been returned to your original payment method. Case #8827364",
    "Your OTP is 123456. Do not share.",
    "Subject: Refund confirmation\nOrder Number: ORD-2025-9981\nItem total: INR 1,999\nRefund amount: INR 1,499.50\nThanks!",
    "Get flat Rs 200 cashback on your next order! Easy refunds & free returns.",
    "REFUND INITIATED | Order NYK123456789 | 799 INR | ETA 5-7 days",
    "Aapke order 56789012 ka refund Rs. 349 initiate kar diya gaya hai.",
    "€12,50 refund 🎉 for booking BK4455667788 — credited today",
]


def write_parity(model):
    rows = []
    for t in PARITY_TEXTS:
        cands = F.amount_candidates(t)
        oc = F.order_candidates(t, cands)
        pred = predict(model, t)
        rows.append({
            'text': t,
            'doc_idx': F.doc_features(t, model.get('lexicon')),
            'amount_cands': [{'start': c['start'], 'end': c['end'], 'value': c['value'],
                              'idx': F.amount_features(t, cands, i)}
                             for i, c in enumerate(cands)],
            'order_cands': [{'text': c['text'], 'idx': F.order_features(t, oc, i)}
                            for i, c in enumerate(oc)],
            'p_refund': round(pred['p_refund'], 6),
            'amount': pred['amount']['value'] if pred['amount'] else None,
            'currency': pred['amount']['currency'] if pred['amount'] else None,
            'order': pred['order'],
        })
    os.makedirs(os.path.dirname(PARITY_OUT), exist_ok=True)
    with open(PARITY_OUT, 'w', encoding='utf-8') as f:
        json.dump({'dim': F.DIM, 'cases': rows}, f, ensure_ascii=False, indent=1)


def main():
    real = load_real()
    lex = json.load(open(LEXICON, encoding='utf-8'))
    train = G.generate(14000, held_out=False, seed=1) + real
    print('training on %d synthetic + %d real messages' % (len(train) - len(real), len(real)))
    doc, amt, order = build(train, lex)
    print('doc=%d amount-candidates=%d order-candidates=%d' % (len(doc), len(amt), len(order)))
    model = {
        'version': 1, 'dim': F.DIM,
        'thresholds': {'doc': DOC_THRESHOLD, 'candidate': CAND_THRESHOLD},
        'lexicon': lex,
        'doc': train_logreg(doc, normalise=True),
        'amount': train_logreg(amt),
        'order': train_logreg(order),
    }
    os.makedirs(os.path.dirname(MODEL_OUT), exist_ok=True)
    with open(MODEL_OUT, 'w', encoding='utf-8') as f:
        json.dump(model, f, separators=(',', ':'))
    print('wrote %s (%d KB)' % (MODEL_OUT, os.path.getsize(MODEL_OUT) // 1024))

    evaluate(model, G.generate(2000, held_out=False, seed=2), 'seen templates (sanity)')
    evaluate(model, G.generate(2000, held_out=True, seed=3), 'HELD-OUT templates (unseen phrasing)')
    write_parity(model)
    print('wrote', PARITY_OUT)


if __name__ == '__main__':
    main()

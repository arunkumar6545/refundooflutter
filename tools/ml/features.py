"""Feature extraction shared by training (Python) and inference (Dart).

lib/services/ml/refund_ml_engine.dart is a line-for-line port of this file.
Any change here MUST be mirrored there, then run `python tools/ml/train.py`
to regenerate test/fixtures/ml_parity.json and the Dart parity test.
"""
import math
import re

DIM = 16381  # prime, so `hash % DIM` mixes well
DOC_CHARS = 3000

_TOK = re.compile(r'[a-z]+|[0-9]+|[^\sa-z0-9]')

# groups: 1=prefix currency, 2=number after prefix, 3=number before suffix, 4=suffix
AMOUNT_RE = re.compile(
    r'(?<![A-Za-z0-9])(?:'
    r'(rs\.?|inr|rupees|usd|eur|gbp|₹|\$|€|£|¥)\s*([0-9]+(?:,[0-9]+)*(?:\.[0-9]{1,2})?)'
    r'|([0-9]+(?:,[0-9]+)*(?:\.[0-9]{1,2})?)\s*(/-|(?:inr|rs\.?|rupees|usd|eur|gbp)\b)'
    r')',
    re.I,
)

ORDER_RE = re.compile(
    r'(?<![A-Za-z0-9\-_/])(?=[A-Za-z0-9\-_/]*[0-9])'
    r'[A-Za-z0-9][A-Za-z0-9\-_/]{4,29}(?![A-Za-z0-9\-_/])'
)


_NON_BMP = re.compile('[\U00010000-\U0010FFFF]')


def normalise(text):
    """Map non-BMP chars (emoji) to one BMP char so Python code points and Dart
    UTF-16 units agree on lengths, offsets and tokens. Idempotent."""
    return _NON_BMP.sub('\ufffd', text)


def tokenize(text):
    out = []
    for t in _TOK.findall(text.lower()):
        if '0' <= t[0] <= '9':
            t = 'D' * min(len(t), 4)
        out.append(t)
    return out


def hash_feature(s):
    """djb2 over UTF-16 code units. Uses only multiplications that stay below
    2^53 so Dart-on-web (JS doubles) gives identical results."""
    h = 5381
    b = s.encode('utf-16-le')
    for i in range(0, len(b), 2):
        u = b[i] | (b[i + 1] << 8)
        h = (h * 33 + u) % 4294967296
    return h % DIM


def _indices(feats):
    return sorted({hash_feature(f) for f in feats})


# ── document-level (is this a refund message?) ───────────────────────────────
def doc_features(text, lexicon=None):
    """lexicon: {group: [lowercase substrings]} shipped inside the model file,
    so Dart and Python always use the same one."""
    text = normalise(text)
    cut = text[:DOC_CHARS]
    toks = tokenize(cut)
    feats = set()
    for t in toks:
        feats.add('u:' + t)
        if len(t) >= 5 and 'a' <= t[0] <= 'z':
            feats.add('s:' + t[:4])
    for a, b in zip(toks, toks[1:]):
        feats.add('b:%s_%s' % (a, b))
    if lexicon:
        low = cut.lower()
        hit = sorted(g for g in lexicon if any(w in low for w in lexicon[g]))
        for g in hit:
            feats.add('g:' + g)
        for i in range(len(hit)):
            for j in range(i + 1, len(hit)):
                feats.add('gg:%s_%s' % (hit[i], hit[j]))
        n_amt = len(amount_candidates(cut))
        feats.add('n_amt:%d' % min(n_amt, 3))
        for g in hit:
            if n_amt:
                feats.add('ga:' + g)
    return _indices(feats)


# ── amount candidates ────────────────────────────────────────────────────────
def amount_candidates(text):
    """Returns list of dicts: start, end, value, currency, side, decimal."""
    out = []
    text = normalise(text)
    for m in AMOUNT_RE.finditer(text):
        if m.group(1) is not None:
            num, cur, side = m.group(2), m.group(1), 'pre'
        else:
            num, cur, side = m.group(3), m.group(4), 'suf'
        # "12,50" (one comma, 1-2 digits after) is a decimal comma, not thousands
        norm = num.replace(',', '.') if re.fullmatch(r'[0-9]+,[0-9]{1,2}', num) else num.replace(',', '')
        try:
            value = float(norm)
        except ValueError:
            continue
        out.append({
            'start': m.start(), 'end': m.end(), 'value': value,
            'currency': cur.lower().strip(), 'side': side,
            'decimal': '.' in num,
        })
    return out


def _sides(text, start, end, nl, nr):
    text = normalise(text)
    left = tokenize(text[max(0, start - 80):start])[-nl:]
    right = tokenize(text[end:end + 80])[:nr]
    return left, right


def _context(feats, left, right):
    for i, t in enumerate(reversed(left)):
        feats.add('L:' + t)
        if i < 3:
            feats.add('L%d:%s' % (i + 1, t))
    for i, t in enumerate(right):
        feats.add('R:' + t)
        if i < 3:
            feats.add('R%d:%s' % (i + 1, t))
    if len(left) >= 2:
        feats.add('LL:%s_%s' % (left[-2], left[-1]))
    if len(right) >= 2:
        feats.add('RR:%s_%s' % (right[0], right[1]))


def amount_features(text, cands, i):
    c = cands[i]
    feats = set()
    left, right = _sides(text, c['start'], c['end'], 6, 6)
    _context(feats, left, right)
    feats.add('cur:' + c['currency'])
    feats.add('side:' + c['side'])
    feats.add('dec:' + ('1' if c['decimal'] else '0'))
    feats.add('rank:%d' % min(i, 3))
    feats.add('cnt:%d' % min(len(cands), 4))
    return _indices(feats)


# ── order-id candidates ──────────────────────────────────────────────────────
def order_candidates(text, amounts):
    out = []
    text = normalise(text)
    for m in ORDER_RE.finditer(text):
        in_amt = any(a['start'] < m.end() and m.start() < a['end'] for a in amounts)
        out.append({'start': m.start(), 'end': m.end(), 'text': m.group(0),
                    'in_amount': in_amt})
    return out


def _shape(s):
    chars = []
    for ch in s:
        if 'a' <= ch <= 'z':
            k = 'a'
        elif 'A' <= ch <= 'Z':
            k = 'A'
        elif '0' <= ch <= '9':
            k = 'd'
        else:
            k = ch
        if not chars or chars[-1] != k:
            chars.append(k)
    return ''.join(chars)


def order_features(text, cands, i):
    c = cands[i]
    feats = set()
    left, right = _sides(text, c['start'], c['end'], 4, 3)
    _context(feats, left, right)
    feats.add('shape:' + _shape(c['text']))
    feats.add('len:%d' % (len(c['text']) // 3))
    feats.add('amt:' + ('1' if c['in_amount'] else '0'))
    feats.add('rank:%d' % min(i, 3))
    return _indices(feats)


# ── scoring ──────────────────────────────────────────────────────────────────
def sigmoid(z):
    if z >= 0:
        return 1.0 / (1.0 + math.exp(-z))
    e = math.exp(z)
    return e / (1.0 + e)


def score(model, idx, normalise=False):
    w = model['w']
    z = model['bias'] + sum(w.get(str(i), 0.0) for i in idx)
    if normalise and idx:
        z = model['bias'] + (z - model['bias']) / math.sqrt(len(idx))
    return sigmoid(z)

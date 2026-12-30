# On-device refund extraction model

Small hashed-feature logistic models, trained in Python (numpy only) and run in
pure Dart (`lib/services/ml/`). Three models:

| model  | job |
|--------|-----|
| doc    | is this message a refund? |
| amount | which currency amount in the message is the refund amount? |
| order  | which token is the order / reference id? |

## Retrain

    python tools/ml/train.py

Writes `assets/ml/refund_model.json` and `test/fixtures/ml_parity.json`, then
prints precision/recall/accuracy against the old regex parser. The held-out
table uses templates unseen in training; trust that one, not the "seen" one.

## Add real data (recommended)

Create `tools/ml/data/real_samples.jsonl`, one object per line:

    {"text": "...", "is_refund": true, "amount": 499.0, "order": "OD123"}
    {"text": "...", "is_refund": false, "amount": null, "order": null}

Include non-refund look-alikes (debit alerts, OTPs, promos, refund policies).
Remove personal data before adding messages. Then retrain.

## Keeping Dart and Python in sync

`tools/ml/features.py` and `lib/services/ml/refund_ml_engine.dart` must stay
identical. After editing either, retrain and run `flutter test
test/services/refund_ml_test.dart`; it checks feature indices and predictions
against the Python output.

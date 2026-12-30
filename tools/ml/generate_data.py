"""Synthetic refund / non-refund message generator.

This is a bootstrap dataset. Real labelled messages should be added through
data/real_samples.jsonl (see README.md) and will be mixed into training.

Templates are split by index: every 4th template is held out for evaluation,
so reported accuracy measures *unseen phrasing*, not memorised templates.
"""
import random
import re

MERCHANTS = ['Amazon', 'Flipkart', 'Myntra', 'Swiggy', 'Zomato', 'Nykaa', 'Ajio',
             'MakeMyTrip', 'BookMyShow', 'Uber', 'Meesho', 'Croma', 'Netflix',
             'IRCTC', 'Apple', 'Walmart', 'Best Buy', 'Target', 'eBay', 'Etsy',
             'BigBasket', 'Blinkit', 'Ola', 'Airtel', 'Jio']
BANKS = ['HDFC Bank', 'ICICI Bank', 'SBI', 'Axis Bank', 'Kotak', 'Chase',
         'Barclays', 'HSBC', 'Yes Bank', 'PNB', 'Citi']

POS = [
    "Refund of {amt} for your {m} order {order} has been initiated. It will be credited to your {bank} account in {days} business days.",
    "Hi, your refund of {amt} has been processed successfully. Order ID: {order}. Amount will reflect in 3-5 working days. - {m}",
    "{amt} has been credited back to your {bank} card ending {last4} against order #{order}. Thanks, {m}",
    "Dear Customer, we have reversed {amt} to your original payment method for the cancelled order {order}.",
    "Your {m} refund is on its way! {amt} will be returned to your UPI ID within {days} days. Ref no {order}.",
    "Good news! We've issued a refund for order {order}. Amount: {amt}. Original order total was {oamt}.",
    "Money back alert: {amt} credited to your {m} wallet for the returned item. Order {order}.",
    "Transaction reversal: {amt} has been reversed to your a/c XX{last4} on {date}. Ref {order}. Avl Bal {oamt}.",
    "Your return for order {order} has been received. We've started the refund of {amt} to your {bank}. Expect it within {days} days.",
    "REFUND INITIATED | Order {order} | Refund amount {amt} | Mode: Original source | ETA {days} days",
    "{m}: Your cancellation is confirmed and {amt} will be refunded to your account in {days} working days. Order total was {oamt}.",
    "We're sorry your trip was cancelled. A full refund of {amt} has been approved and will be reflected on your statement within {days} days. Booking {order}.",
    "Your refund request has been approved. {amt} is being sent back to your {bank} credit card. Case number {order}.",
    "Failed transaction of {amt} auto-refunded to your account. Txn ID {order}. Avl bal: {oamt}",
    "Hello! Your payment of {oamt} had a partial refund of {amt} for the missing item in order {order}.",
    "Refund update for {m}: {amt} refunded to your original payment mode. Order {order}. Contact support for queries.",
    "{amt} returned to your account ending {last4} by {m} as a refund for order {order}.",
    "Chargeback of {amt} has been credited to your {bank} account. Dispute reference {order}.",
    "Your {m} order {order} was cancelled and the amount {amt} has been refunded to your {bank} debit card. It may take {days} days to show.",
    "Credit alert: {amt} received from {m} towards refund of order {order} on {date}.",
    "We have processed your refund. You should see {amt} back in your account in {days} business days. Order number: {order}. Original charge: {oamt}.",
    "Reimbursement of {amt} has been initiated for your claim {order}. Funds arrive in {days} days.",
    "Update: refund completed. {amt} has been transferred to your {m} Pay balance. Order {order}.",
    "Subject: Your refund is complete\nHi,\nWe've refunded {amt} to your original payment method for order {order}.\nIt may take {days} business days to appear. Order total: {oamt}.\nThanks, {m} Support",
    "Subject: Refund confirmation\nDear customer,\nOrder Number: {order}\nItem total: {oamt}\nRefund amount: {amt}\nRefund to: {bank} card ending {last4}\nThank you for shopping with {m}.",
    "Subject: We've processed your return\nYour return has been received at our warehouse. {amt} has been refunded to your account. Shipping charges of {oamt} are non-refundable.",
    "Aapke order {order} ka refund {amt} initiate kar diya gaya hai. {days} din mein aapke account mein aa jayega. -{m}",
    "{m}: {amt} ka refund aapke {bank} account mein credit ho gaya hai. Order {order}.",
    "Your refund of {amt} for order {order} was credited on {date}. Your {bank} available balance is {oamt}.",
    "Booking {order} cancelled. {m} has initiated {amt} refund. Cancellation fee {oamt} deducted.",
    "Your {m} refund ({amt}) for return #{order} is pending approval and will be sent to your bank once the item is inspected.",
    "UPI refund: {amt} credited to your account via UPI from {m}. UPI Ref {order}. Date {date}.",
    "Sorry for the trouble. {amt} will be put back into your original payment method within {days} days. Reference {order}.",
    "Your money is safe. The {amt} deducted for order {order} has been returned to your account.",
]

NEG = [
    "{amt} debited from your {bank} a/c XX{last4} on {date} towards {m}. UPI Ref {order}. Avl Bal {oamt}.",
    "Your OTP for {m} is 482913. Do not share it with anyone. Valid for 10 minutes.",
    "Thank you for your order {order}! Total {amt}. Estimated delivery {date}.",
    "Your {m} order {order} has been shipped. Pay {amt} on delivery.",
    "Flat {amt} cashback on your next order at {m}! Use code SAVE{last4}. Hurry, offer ends {date}.",
    "{amt} credited to your {bank} a/c XX{last4} on {date} by NEFT-{m} SALARY. Avl bal {oamt}",
    "Payment of {amt} received for {m} order {order}. Thank you.",
    "Your {m} bill of {amt} is due on {date}. Pay now to avoid late fees.",
    "Dear customer, a refund policy applies to cancellations. Please read our terms: items can be returned within {days} days for a refund. Order {order}.",
    "Want to return order {order}? Start your return in the app. Refunds are issued after pickup. Item price {amt}.",
    "Your return pickup for order {order} is scheduled for {date}. Please keep the item packed.",
    "Recharge of {amt} successful on your {m} number. Txn {order}.",
    "Your {bank} credit card statement of {amt} is generated. Minimum due {oamt}. Due {date}.",
    "Spent {amt} on your {bank} card ending {last4} at {m} on {date}. Not you? Call support.",
    "Subject: Your {m} receipt\nOrder {order}\nSubtotal {oamt}\nTotal charged {amt}\nThanks for shopping!",
    "Subject: Weekly deals from {m}\nUp to {amt} off on top brands. Shop now. Free returns and easy refunds on all orders.",
    "Your balance is {amt}. Mini statement: last txn {oamt} on {date}.",
    "You have won {amt} in the {m} lucky draw! Claim now.",
    "Hi, how was your order {order}? Rate your experience.",
    "EMI of {amt} debited towards loan A/c {order} on {date}.",
    "Your {m} subscription renews on {date} for {amt}. Cancel anytime to avoid being charged.",
    "Subject: Return window closing\nYour return window for order {order} closes on {date}. Item price {amt}.",
    "Aapke account mein {amt} credit hua hai salary ke roop mein. Balance {oamt}.",
    "Your cab fare was {amt}. Trip ID {order}. Thanks for riding with {m}.",
    "{m}: Your payment of {amt} failed. Please retry. Txn {order}.",
    "Cashback of {amt} credited to your {m} wallet for completing the offer.",
    "Reminder: {m} order {order} payment of {amt} pending.",
    "Dear Customer, your account {order} was debited {amt}. Refunds, if any, will be notified separately.",
    "Welcome to {m}! Get {amt} off your first order. Terms apply.",
]

_INR = [
    lambda n: 'Rs %s' % n, lambda n: 'Rs.%s' % n, lambda n: 'Rs. %s' % n,
    lambda n: 'Rs %s/-' % n, lambda n: 'INR %s' % n, lambda n: 'INR%s' % n,
    lambda n: '₹%s' % n, lambda n: '₹ %s' % n, lambda n: '%s INR' % n,
    lambda n: 'Rupees %s' % n, lambda n: 'Rs.%s/-' % n,
]
_USD = [lambda n: '$%s' % n, lambda n: '$ %s' % n, lambda n: 'USD %s' % n,
        lambda n: '%s USD' % n]
_EUR = [lambda n: '€%s' % n, lambda n: 'EUR %s' % n]
_GBP = [lambda n: '£%s' % n, lambda n: 'GBP %s' % n]
_FAMILIES = [(_INR, 0.7), (_USD, 0.15), (_EUR, 0.08), (_GBP, 0.07)]
_SYMBOL = [_INR, _USD, _EUR, _GBP]
_SYM = ['₹', '$', '€', '£']


def _indian(n):
    s = str(n)
    if len(s) <= 3:
        return s
    head, tail = s[:-3], s[-3:]
    parts = []
    while len(head) > 2:
        parts.insert(0, head[-2:])
        head = head[:-2]
    if head:
        parts.insert(0, head)
    return ','.join(parts + [tail])


def _number(rng, indian_style):
    whole = rng.choice([rng.randint(49, 999), rng.randint(1000, 9999),
                        rng.randint(10000, 199999)])
    frac = rng.choice([0, 0, rng.randint(1, 99)]) if rng.random() < 0.5 else 0
    value = whole + frac / 100.0
    style = rng.choice(['plain', 'comma'])
    w = _indian(whole) if (indian_style and style == 'comma') else (
        '{:,}'.format(whole) if style == 'comma' else str(whole))
    if frac:
        txt = '%s.%02d' % (w, frac)
    else:
        txt = w + rng.choice(['', '', '.00', '.0'])
    return value, txt


def _order_id(rng):
    k = rng.randint(0, 6)
    d = lambda n: ''.join(rng.choice('0123456789') for _ in range(n))
    if k == 0:
        return '%s-%s-%s' % (d(3), d(7), d(7))
    if k == 1:
        return 'OD' + d(rng.randint(12, 18))
    if k == 2:
        return 'ORD-%d-%s' % (rng.randint(2022, 2026), d(4))
    if k == 3:
        return d(rng.randint(6, 10))
    if k == 4:
        return ''.join(rng.choice('ABCDEFGHJKLMNPQRSTUVWXYZ') for _ in range(3)) + d(rng.randint(5, 8))
    if k == 5:
        return 'RFD' + d(rng.randint(7, 10))
    return '%s%s' % (rng.choice(['FK', 'NYK', 'MMT', 'BK']), d(rng.randint(8, 12)))


def _date(rng):
    k = rng.randint(0, 2)
    d, m, y = rng.randint(1, 28), rng.randint(1, 12), rng.randint(2023, 2026)
    if k == 0:
        return '%02d-%02d-%d' % (d, m, y)
    if k == 1:
        return '%02d/%02d/%02d' % (d, m, y % 100)
    return '%d-%s-%02d' % (d, ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'][m % 6], y % 100)


def split_templates(templates):
    train = [t for i, t in enumerate(templates) if i % 4 != 3]
    held = [t for i, t in enumerate(templates) if i % 4 == 3]
    return train, held


def render(rng, template, is_refund):
    fam_i = rng.choices(range(4), weights=[w for _, w in _FAMILIES])[0]
    fam = _SYMBOL[fam_i]
    indian = fam_i == 0
    amt_v, amt_n = _number(rng, indian)
    oamt_v, oamt_n = _number(rng, indian)
    fmt_a = rng.choice(fam)
    fmt_o = rng.choice(fam)
    order = _order_id(rng)
    fields = dict(
        amt=fmt_a(amt_n), oamt=fmt_o(oamt_n), order=order, m=rng.choice(MERCHANTS),
        bank=rng.choice(BANKS), days=rng.choice(['3', '5', '7', '3-5', '5-7', '7-10']),
        last4='%04d' % rng.randint(0, 9999), date=_date(rng))
    text = template.format(**fields)
    if rng.random() < 0.12:
        text = text.upper()
    if rng.random() < 0.1:
        text = text + ' ' + rng.choice(['-' + fields['m'], 'Regards ' + fields['m'], 'T&C apply'])
    return {
        'text': text,
        'is_refund': is_refund,
        'amount': amt_v if is_refund else None,
        'order': order if (is_refund and '{order}' in template) else None,
        'currency': _SYM[fam_i],
    }


# ── compositional grammar: [a|b|c] picks one; {slot} is filled by render() ──
OPENERS = ['', '', 'Hi, ', 'Dear Customer, ', 'Good news! ', 'Update: ', 'Hello, ',
           'Subject: [Your refund|Refund update|Payment update]\n', '{m}: ', 'Alert: ',
           'Dear [Sir|Madam|User], ', 'Namaste, ', 'Thank you for contacting {m}. ']
POS_EVENTS = [
    'a refund of {amt} has been [initiated|processed|approved|issued]',
    '{amt} has been [refunded|reversed|returned|credited back|sent back|put back] to your [original payment method|{bank} account|{bank} card ending {last4}|UPI ID|wallet]',
    "we've [refunded|reversed|returned|issued] {amt} to your [original payment method|{bank} account|card]",
    'your refund of {amt} is [on its way|being processed|complete|confirmed]',
    '{amt} refund [initiated|processed|credited] successfully',
    'we have credited {amt} back to your [account|card|wallet]',
    'the {amt} [charged|deducted|debited] has been [reversed|returned|refunded]',
    'Refund amount: {amt}',
    'reversal of {amt} done to your a/c XX{last4}',
    'your money ({amt}) has been returned',
    'a [partial|full] refund of {amt} has been [approved|credited|sent]',
    '{amt} will be [refunded|returned|credited back|reversed] to your [original payment method|account|card]',
    '[refund|reversal|chargeback] of {amt} [is complete|has been completed|has been posted]',
    'we are [pleased|happy] to inform you that {amt} has been refunded',
    'you have been refunded {amt}',
    '{amt} [has been|was] [credited|added] to your [account|wallet|card] as a refund',
    'the amount of {amt} will be put back into your account',
    'we have initiated a refund for {amt}',
    'refund for the cancelled [order|booking|ticket] is done: {amt}',
    'your return is [accepted|received] and {amt} is on the way back to you',
    'reimbursement of {amt} [initiated|credited]',
    '{amt} [credited|returned] to your account against your [return|cancellation|failed payment]',
    'full refund ({amt}) issued',
    'refund processed: {amt} [returned|credited] to source',
    'we have reversed the [failed|duplicate|cancelled] transaction of {amt}',
    'auto-refund of {amt} [done|completed]',
    'Money back: {amt} [credited|returned] to you',
    'your cancellation is confirmed. {amt} will [reach|come back to] your [account|card] shortly',
]
NEG_EVENTS = [
    '{amt} [debited from|spent on|paid from|withdrawn from] your {bank} [a/c|card] XX{last4} at {m} on {date}',
    '{amt} credited to your {bank} a/c XX{last4} by [NEFT|IMPS|UPI] [salary|interest|payroll] on {date}',
    '[Get|Win|Earn] [flat|up to] {amt} [off|cashback] on [your next order|your first order] at {m}',
    'your {m} bill of {amt} is [due on {date}|overdue|generated]',
    'Refund policy: [items can be returned within {days} days|refunds are processed in {days} days after pickup|refunds apply as per terms]. Item price {amt}',
    'if you cancel, you [will|may] get a refund of up to {amt}',
    'want a refund? [Tap here|Visit the app|Call support] to start your return. Item price {amt}',
    'payment of {amt} [received|successful|failed] for {m}',
    'your {m} subscription renews on {date} for {amt}',
    'EMI of {amt} [debited|due] on {date}',
    'your OTP for the {amt} transaction is 482913. Do not share it',
    'you [spent|paid] {amt} at {m} using your {bank} card',
    'your order total is {amt}. [Pay on delivery|Delivery by {date}]',
    'available balance in your {bank} a/c XX{last4} is {amt}',
    'recharge of {amt} [successful|done]',
    'special offer: {amt} off. [Free returns|Easy refunds] on all items',
    '{m} [lucky draw|offer]: you have won {amt}',
    'your return window closes on {date}. Item price {amt}',
    'cashback of {amt} [credited|earned] on your {m} [wallet|purchase]',
    'rate your experience. Order total was {amt}',
    'your insurance premium {amt} is due on {date}',
    'reminder: {amt} pending for {m}',
    'we could not process your payment of {amt}. Please retry',
    'a refund request can be raised within {days} days. Charges {amt} apply',
]
ORDER_CLAUSES = ['for [order|booking|return|ticket|cancellation] {order}', 'Order ID: {order}',
                 'Ref no {order}', '(Ref: {order})', 'against order #{order}', 'Txn ID {order}']
TIMING = ['It will [reflect|show up|arrive] in your [account|statement] within {days} [days|working days|business days].',
          'Expect it in {days} days.', 'ETA {days} days.', '']
DISTRACT = ['Order total: {oamt}.', 'Cancellation fee {oamt} deducted.', 'Avl bal {oamt}.',
            'Original charge was {oamt}.', 'Shipping {oamt} is non-refundable.', '', '', '']
CLOSERS = ['', '', '- {m}', 'Thanks, {m}', 'Regards,\n{m} Support', 'T&C apply']


def _pick(rng, s):
    return re.sub(r'\[([^\]]+)\]', lambda m: rng.choice(m.group(1).split('|')), s)


def _compose(rng, event, with_order_p):
    parts = [rng.choice(OPENERS), event]
    out = _pick(rng, parts[0]) + _pick(rng, event)
    if rng.random() < with_order_p:
        out += ' ' + _pick(rng, rng.choice(ORDER_CLAUSES))
    out += '.'
    t = _pick(rng, rng.choice(TIMING))
    if t:
        out += ' ' + t
    d = rng.choice(DISTRACT)
    if d:
        out += ' ' + d
    c = rng.choice(CLOSERS)
    if c:
        out += ' ' + c
    # a single sentence-initial lowercase letter is common in SMS; keep as is
    return out


def generate(n, held_out, seed, composed_share=0.6):
    rng = random.Random(seed)
    pos_tr, pos_ho = split_templates(POS)
    neg_tr, neg_ho = split_templates(NEG)
    ev_pos_tr, ev_pos_ho = split_templates(POS_EVENTS)
    ev_neg_tr, ev_neg_ho = split_templates(NEG_EVENTS)
    pos = pos_ho if held_out else pos_tr
    neg = neg_ho if held_out else neg_tr
    ev_pos = ev_pos_ho if held_out else ev_pos_tr
    ev_neg = ev_neg_ho if held_out else ev_neg_tr
    data = []
    for _ in range(n):
        is_ref = rng.random() < 0.5
        if rng.random() < composed_share:
            ev = rng.choice(ev_pos if is_ref else ev_neg)
            t = _compose(rng, ev, 0.55 if is_ref else 0.35)
            # escape nothing: composed text only uses {slots}
            data.append(render(rng, t, is_ref))
        else:
            data.append(render(rng, rng.choice(pos if is_ref else neg), is_ref))
    return data

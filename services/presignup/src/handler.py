"""Trigger Cognito PreSignUp: akun baru langsung aktif tanpa kode verifikasi email.

Email bawaan Cognito dibatasi 50 per hari, jadi verifikasi email dilewati untuk demo.
"""
# ponytail: email belum diverifikasi; aktifkan kode verifikasi + SES jika dipakai sungguhan


def lambda_handler(event, context):
    event["response"]["autoConfirmUser"] = True
    event["response"]["autoVerifyEmail"] = True
    return event

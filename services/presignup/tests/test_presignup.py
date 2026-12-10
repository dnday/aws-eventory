"""Trigger PreSignUp mengaktifkan akun baru. Jalankan: pytest services"""
import importlib.util
import os

SRC = os.path.join(os.path.dirname(__file__), "..", "src", "handler.py")


def test_auto_confirm():
    spec = importlib.util.spec_from_file_location("presignup", SRC)
    h = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(h)
    out = h.lambda_handler({"response": {}}, None)
    assert out["response"] == {"autoConfirmUser": True, "autoVerifyEmail": True}

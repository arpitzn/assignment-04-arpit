"""API route definitions."""

from flask import Blueprint, request, jsonify
import bcrypt
import jwt as pyjwt

from .database import get_db
from .auth import create_token, decode_token

api = Blueprint("api", __name__)


@api.route("/health", methods=["GET"])
def health():
    """Health check endpoint — no authentication required."""
    return jsonify({"status": "healthy", "service": "user-service"}), 200


@api.route("/login", methods=["POST"])
def login():
    """Authenticate user and return a JWT token."""
    data = request.get_json(silent=True)
    if not data or "username" not in data or "password" not in data:
        return jsonify({"error": "username and password are required"}), 400

    username = data["username"]
    password = data["password"]

    conn = get_db()
    cursor = conn.cursor()
    cursor.execute(
        "SELECT id, username, password_hash FROM users WHERE username = ?",
        (username,),
    )
    user = cursor.fetchone()
    conn.close()

    if user is None:
        return jsonify({"error": "invalid credentials"}), 401

    if not bcrypt.checkpw(
        password.encode("utf-8"), user["password_hash"].encode("utf-8")
    ):
        return jsonify({"error": "invalid credentials"}), 401

    token = create_token(user["id"], user["username"])
    return jsonify({"token": token, "username": user["username"]}), 200


@api.route("/verify", methods=["GET"])
def verify():
    """Verify a JWT token — no authentication required at Kong level."""
    auth_header = request.headers.get("Authorization", "")
    if not auth_header.startswith("Bearer "):
        return jsonify({"valid": False, "error": "missing or malformed token"}), 401

    token = auth_header.split(" ", 1)[1]
    try:
        payload = decode_token(token)
        return jsonify({"valid": True, "payload": payload}), 200
    except pyjwt.ExpiredSignatureError:
        return jsonify({"valid": False, "error": "token expired"}), 401
    except pyjwt.InvalidTokenError as exc:
        return jsonify({"valid": False, "error": str(exc)}), 401


@api.route("/users", methods=["GET"])
def list_users():
    """List all users — requires JWT authentication (enforced by Kong)."""
    conn = get_db()
    cursor = conn.cursor()
    cursor.execute("SELECT id, username, email, created_at FROM users")
    users = [dict(row) for row in cursor.fetchall()]
    conn.close()

    return jsonify({"users": users}), 200

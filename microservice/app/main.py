"""Flask application entry point."""

import os
from flask import Flask

from .database import init_db
from .routes import api


def create_app():
    """Create and configure the Flask application."""
    app = Flask(__name__)

    app.config["JSON_SORT_KEYS"] = False

    app.register_blueprint(api)

    with app.app_context():
        init_db()

    return app


app = create_app()

if __name__ == "__main__":
    port = int(os.environ.get("PORT", "5000"))
    app.run(host="0.0.0.0", port=port, debug=False)

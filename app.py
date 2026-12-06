from flask import Flask
from flask import jsonify
import os

app = Flask(__name__)

   @app.route("/")
   def home():
         return "<h1>Hello World!!</h1>"



   @app.route("/health", methods=["GET"])
   def health_check():
         return jsonify({"status" : "healthy"}), 200


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    app.run(host = "0.0.0.0", port = port, debug = False)



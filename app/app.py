from flask import Flask, jsonify

app = Flask(__name__)

TRAINS = [
    {"id": "T100", "from": "Toronto", "to": "Montreal", "departs": "08:00", "seats": 120},
    {"id": "T200", "from": "Toronto", "to": "Ottawa", "departs": "09:30", "seats": 80},
    {"id": "T300", "from": "Montreal", "to": "Quebec City", "departs": "11:15", "seats": 60},
]


@app.get("/healthz")
def healthz():
    return "ok"


@app.get("/trains")
def trains():
    return jsonify(TRAINS)

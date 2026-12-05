"""Связь с запущенным Tabletop Simulator (External Editor API).

TTS слушает порт 39999 на этом компьютере, а свои ответы (print, ошибки,
результат) шлёт на порт 39998. Нужен, чтобы проверять стол без ручного
копирования скриптов.

Команды (из корня репозитория):
    python tools/tts_bridge.py push            — залить собранный скрипт в открытую игру и перезапустить его
                                                 ВНИМАНИЕ: TTS при этом пересохраняет открытую игру поверх
                                                 её файла, а состояние партии сбрасывается. Для идущей партии
                                                 не использовать — лучше заново загрузить собранное сохранение.
    python tools/tts_bridge.py exec "<lua>"    — выполнить Lua в игре и показать ответ
    python tools/tts_bridge.py listen [сек]    — послушать сообщения игры (print, ошибки)

Перед push соберите скрипт: python tools/build_save/build_save.py
"""
import json
import socket
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SEND_PORT = 39999
LISTEN_PORT = 39998

NAMES = {0: "скрипты", 1: "загрузка", 2: "печать", 3: "ошибка", 4: "сообщение",
         5: "ответ", 6: "игра сохранена", 7: "объект создан"}


def send(msg):
    with socket.create_connection(("127.0.0.1", SEND_PORT), timeout=5) as s:
        s.sendall(json.dumps(msg, ensure_ascii=False).encode("utf-8"))


def listen(seconds, stop_on=None):
    """Собирает сообщения TTS за указанное время. stop_on — номер сообщения, после которого выйти."""
    got = []
    srv = socket.create_server(("127.0.0.1", LISTEN_PORT))
    srv.settimeout(0.5)
    end = time.time() + seconds
    try:
        while time.time() < end:
            try:
                conn, _ = srv.accept()
            except socket.timeout:
                continue
            data = b""
            with conn:
                conn.settimeout(2)
                while True:
                    try:
                        chunk = conn.recv(65536)
                    except socket.timeout:
                        break
                    if not chunk:
                        break
                    data += chunk
            try:
                msg = json.loads(data.decode("utf-8"))
            except ValueError:
                continue
            got.append(msg)
            show(msg)
            if stop_on is not None and msg.get("messageID") == stop_on:
                break
    finally:
        srv.close()
    return got


def show(msg):
    mid = msg.get("messageID")
    name = NAMES.get(mid, str(mid))
    if mid == 2:
        print(f"[{name}] {msg.get('message')}")
    elif mid == 3:
        print(f"[{name}] {msg.get('error')} {msg.get('errorMessagePrefix', '')}")
    elif mid == 5:
        print(f"[{name}] {json.dumps(msg.get('returnValue'), ensure_ascii=False)}")
    elif mid in (0, 1):
        print(f"[{name}] получено скриптов: {len(msg.get('scriptStates', []))}")
    else:
        print(f"[{name}] {json.dumps(msg, ensure_ascii=False)[:300]}")


def in_background(fn, *args):
    result = {}
    t = threading.Thread(target=lambda: result.setdefault("v", fn(*args)))
    t.start()
    time.sleep(0.3)  # дать слушателю открыть порт
    return t, result


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    if len(sys.argv) < 2:
        print(__doc__)
        return
    cmd = sys.argv[1]
    try:
        if cmd == "push":
            script = (ROOT / "build/global_script.lua").read_text(encoding="utf-8")
            t, _ = in_background(listen, 8)
            send({"messageID": 1, "scriptStates": [{"guid": "-1", "script": script, "ui": ""}]})
            t.join()
        elif cmd == "exec":
            # Возврат значения TTS не присылает, поэтому печатаем результат сами
            code = ("local function __vv() " + sys.argv[2] + " end "
                    "print('Ответ: ' .. JSON.encode(__vv()))")
            t, _ = in_background(listen, 6)
            send({"messageID": 3, "guid": "-1", "script": code})
            t.join()
        elif cmd == "listen":
            listen(float(sys.argv[2]) if len(sys.argv) > 2 else 30)
        else:
            print(__doc__)
    except ConnectionRefusedError:
        print("Tabletop Simulator не отвечает: откройте игру и загрузите стол.")


if __name__ == "__main__":
    main()

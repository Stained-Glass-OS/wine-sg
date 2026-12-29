#!/usr/bin/env python3
"""A stand-in for sg-netmountd (sg-session), for test/npshare-gate.sh: shares that answer when the gate says so.
npshare-daemon.py SOCKET ROOT DIR: a MOUNT of \\\\SERVER\\SHARE waits for DIR/ctl/SHARE, which says "ok" (its files are
those of DIR/files/SHARE), "refuse" (ERR 13: IPC$ of a computer that is there) or "gone" (ERR 113, as for a computer
that is not there). Requests side by side, as the real
one (a process each). DIR/requests: "ask SHARE" as one comes, "SHARE ok" or "SHARE gone" as it is answered."""
import os, shutil, socket, sys, threading, time

sock_path, root, work = sys.argv[1:4]
lock = threading.Lock()

def log(line):
    with lock, open(work + "/requests", "a") as f:
        f.write(line + "\n")

def serve(conn):
    data = b""
    while not data.endswith(b"\n"):
        chunk = conn.recv(4096)
        if not chunk:
            return
        data += chunk
    f = data.decode("utf-8", "replace").rstrip("\n").split("\t")
    server, share = f[1].lower(), f[2].lower()
    log("ask " + share)
    ctl = work + "/ctl/" + share
    end = time.time() + 55
    while not os.path.exists(ctl) and time.time() < end:
        time.sleep(0.05)
    answer = open(ctl).read().strip() if os.path.exists(ctl) else "gone"
    if answer == "ok":
        path = os.path.join(root, "unc", server, share)
        with lock:
            if not os.path.exists(path):
                shutil.copytree(work + "/files/" + share, path + ".new")
                for d, _, names in os.walk(path + ".new"):
                    for n in [d] + [os.path.join(d, x) for x in names]:
                        os.chmod(n, 0o777)
                os.rename(path + ".new", path)
        reply = "OK " + path
    elif answer == "refuse":
        reply = "ERR 13 cannot mount"
    else:
        reply = "ERR 113 cannot mount"
    log(share + " " + answer)
    try:
        conn.sendall((reply + "\n").encode())
    except OSError:
        pass
    conn.close()

srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(sock_path)
os.chmod(sock_path, 0o777)
srv.listen(32)
while True:
    threading.Thread(target=serve, args=(srv.accept()[0],), daemon=True).start()

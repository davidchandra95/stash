"""HTTPS in front of the test server. A file named "down" in the folder makes it drop every
connection, and one named "hold" makes requests wait until it is gone."""
import os, socket, ssl, sys, threading, time

listen, target, cert, key, folder = int(sys.argv[1]), int(sys.argv[2]), *sys.argv[3:6]
context = ssl.create_default_context(ssl.Purpose.CLIENT_AUTH)
context.load_cert_chain(cert, key)


def copy(source, sink):
    try:
        while data := source.recv(65536):
            while os.path.exists(f"{folder}/hold"):
                time.sleep(0.01)
            if os.path.exists(f"{folder}/down"):
                break
            sink.sendall(data)
    except OSError:
        pass
    for end in (source, sink):
        try:
            end.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass


def serve(client):
    try:
        if os.path.exists(f"{folder}/down"):
            return client.close()
        client = context.wrap_socket(client, server_side=True)
        server = socket.create_connection(("127.0.0.1", target))
    except OSError:
        return client.close()
    threading.Thread(target=copy, args=(client, server), daemon=True).start()
    copy(server, client)


with socket.create_server(("127.0.0.1", listen)) as listener:
    while True:
        threading.Thread(target=serve, args=(listener.accept()[0],), daemon=True).start()

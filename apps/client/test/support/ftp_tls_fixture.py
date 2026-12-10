"""Loopback-only implicit FTPS fixture for the opt-in Windows native test."""
import pathlib
import socket
import ssl
import sys
from socketserver import StreamRequestHandler, ThreadingTCPServer


class FtpHandler(StreamRequestHandler):
    def handle(self):
        passive = None
        offset = 0
        protected = False

        def reply(message):
            self.wfile.write((message + "\r\n").encode("ascii"))

        try:
            reply("220 sample")
            while raw := self.rfile.readline(4096):
                verb, _, value = raw.decode("utf-8").strip().partition(" ")
                if verb == "USER":
                    reply("331 password")
                elif verb == "PASS":
                    reply("230 logged in" if value == "test:pass" else "530 refused")
                elif verb == "PROT":
                    protected = value == "P"
                    reply("200 data protection set")
                elif verb == "PWD":
                    reply('257 "/"')
                elif verb == "CWD":
                    reply("250 directory changed")
                elif verb == "EPSV":
                    if passive is not None:
                        passive.close()
                    passive = socket.socket()
                    passive.bind(("127.0.0.1", 0))
                    passive.listen(1)
                    passive.settimeout(10)
                    reply(f"229 Extended Passive Mode (|||{passive.getsockname()[1]}|)")
                elif verb == "SIZE":
                    reply("213 64")
                elif verb == "REST":
                    offset = int(value)
                    reply("350 start position accepted")
                elif verb in ("MLSD", "RETR"):
                    if passive is None or not protected:
                        reply("425 protected passive channel required")
                        continue
                    reply("150 opening data")
                    with passive.accept()[0] as peer:
                        peer.settimeout(4)
                        with context.wrap_socket(peer, server_side=True) as stream:
                            if verb == "MLSD":
                                stream.sendall("type=file;size=64; 片子 演示.MP4\r\n".encode())
                            else:
                                stream.sendall(bytes(range(offset, 64)))
                            try:
                                stream.unwrap().close()
                            except OSError:
                                # A ranged retrieval may finish before the remainder.
                                pass
                    passive.close()
                    passive = None
                    reply("226 completed")
                elif verb == "QUIT":
                    reply("221 closed")
                    return
                else:
                    reply("200 ok")
        finally:
            if passive is not None:
                passive.close()


class FtpServer(ThreadingTCPServer):
    daemon_threads = True

    def get_request(self):
        peer, address = super().get_request()
        try:
            peer.settimeout(10)
            return context.wrap_socket(peer, server_side=True), address
        except OSError:
            peer.close()
            raise


if __name__ == "__main__":
    root = pathlib.Path(sys.argv[1])
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(root / "ftp.pem", root / "ftp.key")
    with FtpServer(("127.0.0.1", 0), FtpHandler) as server:
        (root / "port").write_text(str(server.server_address[1]), encoding="ascii")
        server.serve_forever()

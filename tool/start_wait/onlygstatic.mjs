// A proxy that lets the test browser reach nothing but the renderer's files on www.gstatic.com.
import http from 'node:http'; import net from 'node:net';
http.createServer((q, r) => { r.writeHead(403); r.end(); }).on('connect', (q, s) => { s.on('error', () => {}); if (q.url !== 'www.gstatic.com:443') { s.end('HTTP/1.1 403 Forbidden\r\n\r\n'); return; } const o = net.connect(443, 'www.gstatic.com', () => { s.write('HTTP/1.1 200 OK\r\n\r\n'); o.pipe(s); s.pipe(o); }); o.on('error', () => s.destroy()); }).listen(8700, '127.0.0.1');

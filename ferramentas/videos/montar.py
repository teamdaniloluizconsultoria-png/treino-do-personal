"""Treino do Dia — monta os tutoriais: voz (edge-tts, pt-BR) + telas gravadas (gravar.js) -> videos/<id>.mp4 e capa <id>.jpg.
Uso: python3 ferramentas/videos/montar.py [id]   (precisa de: pip install edge-tts, ffmpeg)"""
import json, os, subprocess, sys, asyncio, shutil, hashlib
import edge_tts

AQUI = os.path.dirname(os.path.abspath(__file__))
SAIDA = os.path.join(AQUI, 'saida')
DESTINO = os.path.join(AQUI, '..', '..', 'videos')
VOZ = 'pt-BR-AntonioNeural'

def rodar(*a):
    subprocess.run(a, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

def duracao(arq):
    r = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', arq], capture_output=True, text=True)
    return float(r.stdout.strip())

async def falar(txt, arq):
    """Voz de uma fala. Guarda em saida/vozes: se o serviço cair no meio, rodar de novo continua de onde parou."""
    guardada = os.path.join(SAIDA, 'vozes', hashlib.sha1((VOZ + txt).encode()).hexdigest()[:16] + '.mp3')
    os.makedirs(os.path.dirname(guardada), exist_ok=True)
    for t in range(8):   # o serviço de voz às vezes derruba ou trava a conexão: tenta de novo
        if os.path.exists(guardada):
            break
        try:
            await asyncio.wait_for(edge_tts.Communicate(txt, VOZ, rate='+6%').save(guardada + '.tmp'), 20)
            os.replace(guardada + '.tmp', guardada)
        except Exception:
            if t == 7:
                raise
            await asyncio.sleep(2 * (t + 1))
    shutil.copy(guardada, arq)

def montar(vid):
    pasta = os.path.join(SAIDA, vid)
    roteiro = json.load(open(os.path.join(pasta, 'roteiro.json')))
    tmp = os.path.join(pasta, 'tmp'); shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
    partes = []
    for i, p in enumerate(roteiro):
        mp3 = os.path.join(tmp, '%02d.mp3' % i)
        asyncio.run(falar(p['fala'], mp3))
        d = duracao(mp3) + (1.2 if i == 0 else 0.7)
        seg = os.path.join(tmp, '%02d.mp4' % i)
        rodar('ffmpeg', '-y', '-loop', '1', '-framerate', '25', '-i', os.path.join(pasta, p['img']), '-i', mp3,
              '-filter_complex', '[0:v]scale=720:1280,format=yuv420p,fade=t=in:st=0:d=0.25[v];[1:a]apad=pad_dur=2,atrim=0:%.2f,aformat=sample_rates=44100:channel_layouts=mono[a]' % d,
              '-map', '[v]', '-map', '[a]', '-t', '%.2f' % d, '-c:v', 'libx264', '-preset', 'medium', '-tune', 'stillimage', '-crf', '26',
              '-c:a', 'aac', '-b:a', '64k', '-r', '25', seg)
        partes.append(seg)
    lista = os.path.join(tmp, 'lista.txt')
    open(lista, 'w').write(''.join("file '%s'\n" % x for x in partes))
    os.makedirs(DESTINO, exist_ok=True)
    final = os.path.join(DESTINO, vid + '.mp4')
    rodar('ffmpeg', '-y', '-f', 'concat', '-safe', '0', '-i', lista, '-c', 'copy', '-movflags', '+faststart', final)
    rodar('ffmpeg', '-y', '-i', os.path.join(pasta, '00.png'), '-vf', 'scale=360:640', '-q:v', '4', os.path.join(DESTINO, vid + '.jpg'))
    shutil.rmtree(tmp, ignore_errors=True)
    print(vid, '%.0f s' % duracao(final), '%.1f MB' % (os.path.getsize(final) / 1e6))

if __name__ == '__main__':
    so = sys.argv[1] if len(sys.argv) > 1 else None
    for v in sorted(os.listdir(SAIDA)):
        if (not so or so == v) and os.path.exists(os.path.join(SAIDA, v, 'roteiro.json')):
            montar(v)

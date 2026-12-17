# Tutoriais em vídeo (Treino do Dia)

Vídeos curtos (30–55 s, 720×1280, ~1 MB) feitos com as telas da **demonstração** (dados fictícios) e voz sintética em português.
Ficam em `/videos/<id>.mp4` + capa `<id>.jpg` e aparecem no app em **Menu → Tutoriais em vídeo** (`TUTORIAIS` no `index.html`).
O de primeiro acesso do aluno vai junto no convite do WhatsApp.

## Refazer depois de mudar o app
1. Servidor local na pasta **acima** do repositório: `python3 -m http.server 8765` (o app fica em `/treino-do-personal/`).
2. Telas: `node ferramentas/videos/gravar.js [id]` → `ferramentas/videos/saida/<id>/` (fora do git). Confira as imagens.
3. Voz + vídeo: `pip install edge-tts` e `python3 ferramentas/videos/montar.py [id]` → `videos/`.
   No ambiente de nuvem do Claude o edge-tts precisa do certificado do proxy no `certifi` (`cat /root/.ccr/ca-bundle.crt >> $(python3 -c "import certifi;print(certifi.where())")`).
4. Commit e `bash ferramentas/publicar.sh`.

Os roteiros (fala de cada tela, o que clicar e o que destacar) estão no objeto `R` do `gravar.js`.
Vídeo novo: criar o roteiro em `R`, gravar, montar e incluir o id em `TUTORIAIS` no `index.html`.

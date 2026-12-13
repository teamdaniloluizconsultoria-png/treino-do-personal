# Biblioteca completa: todos os exercícios do Free Exercise DB (domínio público) com nome em português.
# Pedido do Danilo (2026-12-13): "todos os exercícios que existem no banco de imagens".
# Os nomes estão em ferramentas/biblioteca_completa.tsv (id, nome, grupo, midia_url, dica).
# Os 184 que já estavam na biblioteca (ferramentas/biblioteca.py) não entram aqui; Burpees, Jumping_Jacks
# e Shadow_Boxing também não (já existem com outro nome e não têm foto no banco).
# Gera o INSERT (nome repetido é ignorado):  python3 ferramentas/biblioteca_completa.py > /tmp/completa.sql
import os
AQUI = os.path.dirname(os.path.abspath(__file__))
def q(t): return "'" + t.replace("'", "''") + "'"
linhas = [l.rstrip('\n').split('\t') for l in open(os.path.join(AQUI, 'biblioteca_completa.tsv'), encoding='utf-8') if l.strip() and not l.startswith('#')]
print('INSERT INTO public.exercicios (nome, grupo, midia_url, dica) VALUES')
print(',\n'.join('(' + ', '.join(q(c) for c in (n, g, m, d)) + ')' for (_id, n, g, m, d) in linhas))
print('ON CONFLICT DO NOTHING;')

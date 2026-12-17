#!/usr/bin/env python3
"""Saca de las sesiones de Claude Code los fallos y lo que funcionó después.

Lee ~/.claude/projects/<carpeta>/*.jsonl y, por cada llamada a una herramienta que
falló, imprime la llamada, el error recortado y la siguiente llamada de la misma
herramienta que sí funcionó. También imprime los mensajes cortos del usuario que
suenan a corrección («no», «eso no», «mal»…). La salida va recortada para que
quepa en el contexto: solo lo que sirve para aprender.

Uso:
  errores.py                    # proyecto de la carpeta actual, últimos 14 días
  errores.py --dias 30
  errores.py --proyecto ~/Development/TrackApp-IOS
  errores.py --todos            # todos los proyectos del equipo
"""
import argparse
import json
import os
import re
import sys
import time
from pathlib import Path

CORRECCION = re.compile(
    r"^(no\b|eso no|mal\b|está mal|no es|te equivocas|otra vez|ya te dije|no hagas|para\b|wrong|that's not)",
    re.I,
)


def carpeta_de(proyecto: Path) -> str:
    # Claude Code guarda cada proyecto con la ruta absoluta y los separadores cambiados por «-».
    return re.sub(r"[^A-Za-z0-9]", "-", str(proyecto.resolve()))


def corto(texto, n=220):
    texto = " ".join(str(texto).split())
    return texto if len(texto) <= n else texto[: n - 1] + "…"


def entrada(tool_input):
    if not isinstance(tool_input, dict):
        return corto(tool_input)
    for clave in ("command", "file_path", "pattern", "url", "query", "path"):
        if clave in tool_input:
            return corto(tool_input[clave])
    return corto(json.dumps(tool_input, ensure_ascii=False))


def contenido(c):
    if isinstance(c, list):
        return " ".join(x.get("text", "") if isinstance(x, dict) else str(x) for x in c)
    return str(c)


def analizar(archivo: Path, salida):
    llamadas = {}  # id -> (herramienta, entrada)
    orden = []  # (id, herramienta, ok)
    errores = []
    correcciones = []
    with archivo.open(encoding="utf-8", errors="replace") as f:
        for linea in f:
            try:
                ev = json.loads(linea)
            except json.JSONDecodeError:
                continue
            msg = ev.get("message") or {}
            partes = msg.get("content")
            if ev.get("type") == "assistant" and isinstance(partes, list):
                for p in partes:
                    if isinstance(p, dict) and p.get("type") == "tool_use":
                        llamadas[p.get("id")] = (p.get("name"), entrada(p.get("input")))
            elif ev.get("type") == "user":
                if isinstance(partes, str):
                    if len(partes) < 300 and CORRECCION.search(partes.strip()):
                        correcciones.append(corto(partes))
                    continue
                if not isinstance(partes, list):
                    continue
                for p in partes:
                    if not isinstance(p, dict):
                        continue
                    if p.get("type") == "text":
                        t = p.get("text", "").strip()
                        if len(t) < 300 and CORRECCION.search(t):
                            correcciones.append(corto(t))
                    if p.get("type") == "tool_result":
                        tid = p.get("tool_use_id")
                        nombre = llamadas.get(tid, ("?", ""))[0]
                        ok = not p.get("is_error")
                        orden.append((tid, nombre, ok))
                        if not ok:
                            errores.append((len(orden) - 1, tid, corto(contenido(p.get("content")), 300)))
    if not errores and not correcciones:
        return 0
    print(f"\n## {archivo.parent.name}/{archivo.name}", file=salida)
    for pos, tid, err in errores:
        nombre, ent = llamadas.get(tid, ("?", ""))
        despues = next(
            (llamadas.get(t, ("?", ""))[1] for t, n, ok in orden[pos + 1 :] if n == nombre and ok),
            None,
        )
        print(f"- FALLÓ {nombre}: {ent}\n  error: {err}", file=salida)
        if despues:
            print(f"  luego funcionó: {despues}", file=salida)
    for c in correcciones:
        print(f"- CORRECCIÓN del usuario: {c}", file=salida)
    return len(errores) + len(correcciones)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--proyecto", default=os.getcwd())
    ap.add_argument("--dias", type=int, default=14)
    ap.add_argument("--todos", action="store_true")
    args = ap.parse_args()

    base = Path.home() / ".claude" / "projects"
    if not base.is_dir():
        sys.exit(f"No hay sesiones en {base}: este equipo no ha usado Claude Code.")
    carpetas = [p for p in base.iterdir() if p.is_dir()] if args.todos else [base / carpeta_de(Path(args.proyecto))]
    limite = time.time() - args.dias * 86400
    total = 0
    for carpeta in carpetas:
        if not carpeta.is_dir():
            sys.exit(f"No hay sesiones para {args.proyecto} ({carpeta.name}).")
        for archivo in sorted(carpeta.glob("*.jsonl"), key=lambda a: a.stat().st_mtime):
            if archivo.stat().st_mtime >= limite:
                total += analizar(archivo, sys.stdout)
    print(f"\nTotal: {total} fallos o correcciones en {args.dias} días.")


if __name__ == "__main__":
    main()

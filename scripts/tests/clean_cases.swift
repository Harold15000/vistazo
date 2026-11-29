// Casos de prueba de AnswerText.clean (se concatena detrás del enum AnswerText real de Config.swift).
let cases: [(String, String)] = [
    ("**114,7 L**", "114,7 L"),
    ("x**2 + y**2", "x**2 + y**2"),
    ("def f(*args, **kwargs):", "def f(*args, **kwargs):"),
    ("#include <stdio.h>", "#include <stdio.h>"),
    ("## Respuesta\nc) 140 kt", "Respuesta\nc) 140 kt"),
    ("```python\nfor i in range(3):\n    print(i)\n```", "for i in range(3):\n    print(i)"),
    ("Usa `git push`", "Usa git push"),
    ("#FF8800", "#FF8800"),
    ("La **b)** es correcta", "La b) es correcta"),
]
var fails = 0
for (input, want) in cases {
    let got = AnswerText.clean(input)
    if got != want {
        fails += 1
        print("FALLO:", input.debugDescription, "→", got.debugDescription, "(esperado", want.debugDescription + ")")
    }
}
print("clean: \(cases.count - fails)/\(cases.count) OK")

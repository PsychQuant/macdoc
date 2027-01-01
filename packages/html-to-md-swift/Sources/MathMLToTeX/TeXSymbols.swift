/// 字元 → TeX。ASCII 只列出在 TeX 裡有特殊意義的。
enum TeXSymbols {
    /// 函數作用、隱形乘號、隱形逗號、隱形加號與零寬字元：畫面上看不到。
    static let invisible: Set<Unicode.Scalar> = [
        "\u{2061}", "\u{2062}", "\u{2063}", "\u{2064}", "\u{200B}", "\u{200C}", "\u{200D}", "\u{2060}", "\u{FEFF}",
    ]

    static let table: [Unicode.Scalar: String] = [
        // 特殊字元
        "\\": "\\backslash", "{": "\\{", "}": "\\}", "$": "\\$", "%": "\\%", "#": "\\#", "&": "\\&",
        "_": "\\_", "~": "\\sim", "−": "-", "′": "'", "″": "''", "‴": "'''", "’": "'",
        // 希臘字母
        "α": "\\alpha", "β": "\\beta", "γ": "\\gamma", "δ": "\\delta", "ε": "\\varepsilon", "ϵ": "\\epsilon",
        "ζ": "\\zeta", "η": "\\eta", "θ": "\\theta", "ϑ": "\\vartheta", "ι": "\\iota", "κ": "\\kappa",
        "λ": "\\lambda", "μ": "\\mu", "µ": "\\mu", "ν": "\\nu", "ξ": "\\xi", "π": "\\pi", "ϖ": "\\varpi",
        "ρ": "\\rho", "ϱ": "\\varrho", "σ": "\\sigma", "ς": "\\varsigma", "τ": "\\tau", "υ": "\\upsilon",
        "φ": "\\varphi", "ϕ": "\\phi", "χ": "\\chi", "ψ": "\\psi", "ω": "\\omega",
        "Γ": "\\Gamma", "Δ": "\\Delta", "Θ": "\\Theta", "Λ": "\\Lambda", "Ξ": "\\Xi", "Π": "\\Pi",
        "Σ": "\\Sigma", "Υ": "\\Upsilon", "Φ": "\\Phi", "Ψ": "\\Psi", "Ω": "\\Omega",
        // 二元運算
        "±": "\\pm", "∓": "\\mp", "×": "\\times", "÷": "\\div", "⋅": "\\cdot", "·": "\\cdot", "∗": "*",
        "∘": "\\circ", "∙": "\\bullet", "•": "\\bullet", "⊕": "\\oplus", "⊗": "\\otimes", "⊙": "\\odot",
        "∧": "\\wedge", "∨": "\\vee", "∩": "\\cap", "∪": "\\cup", "∖": "\\setminus", "⋆": "\\star",
        "†": "\\dagger",
        // 關係
        "≤": "\\leq", "⩽": "\\leqslant", "≥": "\\geq", "⩾": "\\geqslant", "≠": "\\neq", "≈": "\\approx",
        "≃": "\\simeq", "≅": "\\cong", "≡": "\\equiv", "∼": "\\sim", "∝": "\\propto", "≪": "\\ll", "≫": "\\gg",
        "≺": "\\prec", "≻": "\\succ", "⪯": "\\preceq", "⪰": "\\succeq", "∈": "\\in", "∉": "\\notin",
        "∋": "\\ni", "⊂": "\\subset", "⊃": "\\supset", "⊆": "\\subseteq", "⊇": "\\supseteq",
        "∣": "\\mid", "∥": "\\parallel", "⊥": "\\perp", "⊢": "\\vdash", "⊨": "\\models", "≔": ":=",
        // 大型運算子
        "∑": "\\sum", "∏": "\\prod", "∐": "\\coprod", "∫": "\\int", "∬": "\\iint", "∭": "\\iiint",
        "∮": "\\oint", "⋃": "\\bigcup", "⋂": "\\bigcap", "⋁": "\\bigvee", "⋀": "\\bigwedge",
        "⨁": "\\bigoplus", "⨂": "\\bigotimes", "⨀": "\\bigodot",
        // 箭頭
        "→": "\\to", "←": "\\leftarrow", "↔": "\\leftrightarrow", "⇒": "\\Rightarrow", "⇐": "\\Leftarrow",
        "⇔": "\\Leftrightarrow", "↦": "\\mapsto", "↑": "\\uparrow", "↓": "\\downarrow",
        "⟶": "\\longrightarrow", "⟵": "\\longleftarrow", "⟹": "\\Longrightarrow", "⟺": "\\Longleftrightarrow",
        // 其他
        "∞": "\\infty", "∂": "\\partial", "∇": "\\nabla", "∀": "\\forall", "∃": "\\exists", "∄": "\\nexists",
        "¬": "\\neg", "∅": "\\emptyset", "ℓ": "\\ell", "ℏ": "\\hbar", "ℜ": "\\Re", "ℑ": "\\Im", "ℵ": "\\aleph",
        "…": "\\ldots", "⋯": "\\cdots", "⋮": "\\vdots", "⋱": "\\ddots", "√": "\\surd", "∠": "\\angle",
        "°": "{}^{\\circ}", "‖": "\\|", "⟨": "\\langle", "⟩": "\\rangle", "〈": "\\langle", "〉": "\\rangle",
        "⌊": "\\lfloor", "⌋": "\\rfloor", "⌈": "\\lceil", "⌉": "\\rceil",
        "ℝ": "\\mathbb{R}", "ℕ": "\\mathbb{N}", "ℤ": "\\mathbb{Z}", "ℚ": "\\mathbb{Q}", "ℂ": "\\mathbb{C}",
        "ℙ": "\\mathbb{P}",
    ]
}

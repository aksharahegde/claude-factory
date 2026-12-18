# Splits a shell command (stdin) into inspectable records, one per line:
#   S|<segment>  simple command; words unquoted, whitespace inside quotes mapped to \001
#   W|<payload>  nested command to inspect (sh -c arg, eval args, $(..), backticks, <(..)); newlines mapped to \002
#   E|<reason>   command cannot be parsed
BEGIN { RS = "\034"; SP = sprintf("%c", 1); NL = sprintf("%c", 2) }

function emitw(p) { gsub(/\n/, NL, p); print "W|" p }

function add(ch) {
  w = w (ch ~ /[ \t\n]/ ? SP : ch)
  r = r ch
  inw = 1
}

function endword() {
  if (inw) { nw++; WD[nw] = w; RW[nw] = r; w = ""; r = ""; inw = 0 }
}

function parse_hd(s, i,   j, c, qc, n) {
  n = length(s); j = i + 2; HD_STRIP = 0; HD_DELIM = ""
  if (substr(s, j, 1) == "-") { HD_STRIP = 1; j++ }
  while (substr(s, j, 1) == " " || substr(s, j, 1) == "\t") j++
  c = substr(s, j, 1)
  while (j <= n) {
    c = substr(s, j, 1)
    if (c == "'" || c == "\"") {
      qc = c; j++
      while (j <= n && substr(s, j, 1) != qc) { HD_DELIM = HD_DELIM substr(s, j, 1); j++ }
      j++
    } else if (c == "\\") {
      HD_DELIM = HD_DELIM substr(s, j + 1, 1); j += 2
    } else if (c ~ /[ \t\n;&|()<>]/) {
      break
    } else {
      HD_DELIM = HD_DELIM c; j++
    }
  }
  return j
}

function skip_heredoc(s, i, delim, strip,   n, j, line, nxt) {
  n = length(s); HD_OK = 1
  while (i <= n) {
    j = index(substr(s, i), "\n")
    if (j) { line = substr(s, i, j - 1); nxt = i + j } else { line = substr(s, i); nxt = n + 1 }
    if (strip) sub(/^\t+/, "", line)
    if (line == delim) return nxt
    i = nxt
  }
  HD_OK = 0
  return n + 1
}

function find_close(s, i,   n, c, d, q, pend) {
  n = length(s); d = 1; q = ""; pend = 0
  while (i <= n) {
    c = substr(s, i, 1)
    if (q == "'") { if (c == "'") q = ""; i++; continue }
    if (q == "\"") { if (c == "\\") i++; else if (c == "\"") q = ""; i++; continue }
    if (c == "\\") { i += 2; continue }
    if (c == "'" || c == "\"") { q = c; i++; continue }
    if (c == "<" && substr(s, i, 2) == "<<" && substr(s, i, 3) != "<<<") { i = parse_hd(s, i); pend = 1; continue }
    if (c == "\n" && pend) { i = skip_heredoc(s, i + 1, HD_DELIM, HD_STRIP); pend = 0; continue }
    if (c == "(") d++
    else if (c == ")") { d--; if (d == 0) return i }
    i++
  }
  return 0
}

function find_tick(s, i,   n, c) {
  n = length(s)
  while (i <= n) {
    c = substr(s, i, 1)
    if (c == "\\") { i += 2; continue }
    if (c == "`") return i
    i++
  }
  return 0
}

function process(   i, b, k, base, out, p, bk, m, j) {
  i = 1
  while (i <= nw) {
    if (WD[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/) { i++; continue }
    b = WD[i]; sub(/^.*\//, "", b)
    if (b ~ /^(env|command|sudo|doas|nohup|time|exec|builtin|nice|timeout)$/) {
      i++
      while (i <= nw && (WD[i] ~ /^-/ || WD[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/)) {
        if ((b ~ /^(sudo|doas)$/ && WD[i] ~ /^-[ugCDhpRTU]$/) || (b == "nice" && WD[i] == "-n") || (b == "env" && WD[i] ~ /^-[uCS]$/) || (b == "timeout" && WD[i] ~ /^-[sk]$/)) i++
        i++
      }
      if (b == "timeout") i++
      continue
    }
    break
  }
  if (i > nw) return
  base = WD[i]; sub(/^.*\//, "", base)
  out = base
  for (k = i + 1; k <= nw; k++) out = out " " WD[k]
  print "S|" out
  if (base ~ /^(bash|sh|zsh|dash|ksh)$/) {
    cseen = 0; aseen = 0
    for (k = i + 1; k <= nw; k++) {
      if (WD[k] ~ /^-[A-Za-z]*c[A-Za-z]*$/) { cseen = 1; if (k + 1 <= nw) emitw(RW[k + 1]); break }
      if (WD[k] ~ /^[0-9]*(<|>|>>|<<<)$/) { k++; continue }
      if (WD[k] ~ /^[<>]/) continue
      if (WD[k] ~ /^--(version|help)$/ || WD[k] !~ /^-/) aseen = 1
    }
    if (!cseen && !aseen) { print "E|shell reading commands from stdin"; bad = 1 }
  } else if (base == "source" || base == ".") {
    if (WD[i + 1] ~ /^\/(dev\/(stdin|fd\/)|proc\/self\/fd\/)/) { print "E|source from stdin"; bad = 1 }
  } else if (base == "eval") {
    p = ""
    for (k = i + 1; k <= nw; k++) p = p (k > i + 1 ? " " : "") RW[k]
    emitw(p)
  }
  for (k = i + 1; k <= nw; k++) {
    bk = WD[k]; sub(/^.*\//, "", bk)
    if (bk ~ /^(bash|sh|zsh|dash|ksh)$/) {
      for (m = k + 1; m <= nw; m++) {
        if (WD[m] ~ /^-[A-Za-z]*c[A-Za-z]*$/) { if (m + 1 <= nw) emitw(RW[m + 1]); break }
        if (WD[m] !~ /^-/) break
      }
    } else if (bk == "eval") {
      p = ""
      for (m = k + 1; m <= nw; m++) p = p (m > k + 1 ? " " : "") RW[m]
      emitw(p)
    } else if (bk == "xargs") {
      m = k + 1
      while (m <= nw && WD[m] ~ /^-/) { if (WD[m] ~ /^-[nIPLsdEa]$/) m++; m++ }
      p = ""
      for (j = m; j <= nw; j++) p = p (j > m ? " " : "") RW[j]
      if (p != "") emitw(p)
    } else if (WD[k] ~ /^-(exec|execdir|ok|okdir)$/) {
      p = ""
      for (m = k + 1; m <= nw && WD[m] != ";" && WD[m] != "+"; m++) p = p (m > k + 1 ? " " : "") RW[m]
      if (p != "") emitw(p)
    }
  }
}

function endseg() {
  endword()
  if (nw > 0) process()
  nw = 0
}

function addsub() { w = w "$SUBST"; r = r "$SUBST"; inw = 1 }

function substitution(open_at, skip,   k) {
  k = find_close(s, open_at + skip)
  if (!k) { print "E|unterminated substitution"; bad = 1; return n + 1 }
  emitw(substr(s, open_at + skip, k - open_at - skip))
  addsub()
  return k + 1
}

{
  s = $0; n = length(s); i = 1
  nw = 0; w = ""; r = ""; inw = 0; q = ""; pend = 0; bad = 0
  while (i <= n && !bad) {
    c = substr(s, i, 1); nx = substr(s, i + 1, 1)
    if (q == "'") {
      if (c == "'") q = ""; else add(c)
      i++; continue
    }
    if (q == "\"") {
      if (c == "\"") { q = ""; i++; continue }
      if (c == "\\") {
        if (nx == "\n") { i += 2; continue }
        if (index("$`\"\\", nx) > 0 && nx != "") { add(nx); i += 2; continue }
        add(c); i++; continue
      }
      if (c == "$" && nx == "(") { i = substitution(i, 2); continue }
      if (c == "`") {
        k = find_tick(s, i + 1)
        if (!k) { print "E|unterminated backtick"; bad = 1; break }
        emitw(substr(s, i + 1, k - i - 1)); addsub(); i = k + 1; continue
      }
      add(c); i++; continue
    }
    if (c == "\\") {
      if (i < n) { if (nx != "\n") add(nx); i += 2 } else i++
      continue
    }
    if (c == "'" || c == "\"") { q = c; inw = 1; i++; continue }
    if (c == "$" && nx == "(") { i = substitution(i, 2); continue }
    if ((c == "<" || c == ">") && nx == "(") { i = substitution(i, 2); continue }
    if (c == "`") {
      k = find_tick(s, i + 1)
      if (!k) { print "E|unterminated backtick"; bad = 1; break }
      emitw(substr(s, i + 1, k - i - 1)); addsub(); i = k + 1; continue
    }
    if (c == "<" && nx == "<" && substr(s, i, 3) != "<<<") {
      endword(); i = parse_hd(s, i); pend = 1; continue
    }
    if (c == " " || c == "\t") { endword(); i++; continue }
    if (c == "\n") {
      endseg(); i++
      if (pend) {
        i = skip_heredoc(s, i, HD_DELIM, HD_STRIP); pend = 0
        if (!HD_OK) { print "E|unterminated heredoc"; bad = 1 }
      }
      continue
    }
    if (c == ";" || c == "&" || c == "|" || c == "(" || c == ")") { endseg(); i++; continue }
    if (c == "#" && !inw) { while (i <= n && substr(s, i, 1) != "\n") i++; continue }
    add(c); i++
  }
  if (!bad) {
    if (q != "") print "E|unterminated quote"
    else endseg()
  }
}

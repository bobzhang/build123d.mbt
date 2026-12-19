///|
/// How well `query` matches `text` for the command palette, or None when
/// it doesn't: the query's letters must all appear in the text, in order,
/// ignoring case and spaces. Letters that start a word, or follow the
/// letter matched before, count more; letters skipped between matches
/// count a little against, so "stl" finds "Download STL" before
/// "Set length".
pub fn fuzzy_score(query : String, text : String) -> Int32? {
  let q = query.to_lower().to_array().filter(c => c != ' ')
  let t = text.to_lower().to_array()
  let raw = text.to_array()
  let mut score = 0
  let mut at = 0 // the next letter of the text to look at
  let mut previous = -2 // the letter matched before
  for k, c in q {
    let mut found = -1
    // prefer an occurrence that starts a word, if one is ahead and the
    // rest of the query still fits after it
    for i in at..<t.length() {
      if t[i] == c && word_start(raw, i) && fits(q, k + 1, t, i + 1) {
        found = i
        break
      }
    }
    // unless the very next letter matches: that keeps a run going
    if at < t.length() && t[at] == c && previous == at - 1 {
      found = at
    }
    if found < 0 {
      for i in at..<t.length() {
        if t[i] == c {
          found = i
          break
        }
      }
    }
    if found < 0 {
      return None
    }
    score += if found == previous + 1 {
      8
    } else if word_start(raw, found) {
      10
    } else {
      1
    }
    // a gap costs a little (none before the first letter matched)
    if previous >= 0 {
      score -= (found - at).min(3)
    }
    previous = found
    at = found + 1
  }
  Some(score)
}

///|
/// Whether the query's letters from `k` on appear in order in the text
/// from `i` on.
fn fits(q : Array[Char], k : Int32, t : Array[Char], i : Int32) -> Bool {
  let mut k = k
  for j in i..<t.length() {
    if k < q.length() && t[j] == q[k] {
      k += 1
    }
  }
  k == q.length()
}

///|
/// Whether letter `i` of `s` starts a word: the first letter, one after a
/// space or punctuation, or a capital after a small letter.
fn word_start(s : Array[Char], i : Int32) -> Bool {
  if i == 0 {
    return true
  }
  let p = s[i - 1]
  let c = s[i]
  !(p.is_ascii_alphabetic() || p.is_ascii_digit()) ||
  (p.is_ascii_lowercase() && c.is_ascii_uppercase())
}

///|
/// The texts that match `query`, best first, as indices into `texts`;
/// equally good ones keep their order. An empty query matches them all.
/// `also` gives each text other words it can be found by, which match on
/// their own (letters aren't picked from both) and count for less.
pub fn rank(
  query : String,
  texts : Array[String],
  also~ : Array[String] = [],
) -> Array[Int32] {
  let scored : Array[(Int32, Int32)] = []
  for i, text in texts {
    let score = match fuzzy_score(query, text) {
      Some(score) => Some(score)
      None =>
        match also.get(i) {
          Some(words) => fuzzy_score(query, words).map(x => x - 12)
          None => None
        }
    }
    if score is Some(score) {
      scored.push((-score, i))
    }
  }
  scored.sort()
  scored.map(p => p.1)
}

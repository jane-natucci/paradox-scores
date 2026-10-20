// Fuzzy matching for the "press f" achievement search. Pure functions, no DOM.
//
// Every word you type has to match something: the name counts most, the description
// less. A word matches as a prefix of a name word, anywhere inside the name or
// description, as letters in order inside the name (so "bsl" finds "Basileus"), or as
// a word with one typo (for words of 4+ letters).

export function normalize(text) {
  return (text || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase()
}

export function prepare(achievement) {
  const name = normalize(achievement.name)
  const description = normalize(achievement.description)
  return {
    achievement,
    name,
    description,
    nameWords: name.split(/[^a-z0-9]+/).filter(Boolean),
    descriptionWords: description.split(/[^a-z0-9]+/).filter(Boolean)
  }
}

// True if the letters of `needle` appear in order in `haystack`.
function isSubsequence(needle, haystack) {
  let at = 0
  for (const letter of haystack) {
    if (letter === needle[at]) at += 1
    if (at === needle.length) return true
  }
  return false
}

// Edit distance, giving up (returning 2) as soon as it must exceed 1.
function withinOneEdit(a, b) {
  if (Math.abs(a.length - b.length) > 1) return false
  let i = 0
  while (i < a.length && i < b.length && a[i] === b[i]) i += 1
  if (i === a.length && i === b.length) return true
  if (a.length === b.length) return a.slice(i + 1) === b.slice(i + 1) || // substitution
    (a[i] === b[i + 1] && a[i + 1] === b[i] && a.slice(i + 2) === b.slice(i + 2)) // swap
  return a.length > b.length ? a.slice(i + 1) === b.slice(i) : b.slice(i + 1) === a.slice(i)
}

function scoreToken(token, entry) {
  if (entry.name === token) return 120
  if (entry.name.startsWith(token)) return 100
  if (entry.nameWords.some((word) => word.startsWith(token))) return 80
  if (entry.name.includes(token)) return 60
  if (entry.descriptionWords.some((word) => word.startsWith(token))) return 40
  if (entry.description.includes(token)) return 30
  if (token.length >= 3 && isSubsequence(token, entry.name)) return 20
  if (token.length >= 4) {
    if (entry.nameWords.some((word) => withinOneEdit(token, word.slice(0, token.length)) || withinOneEdit(token, word))) return 25
    if (entry.descriptionWords.some((word) => withinOneEdit(token, word))) return 15
  }
  return 0
}

// Total score for the whole query, or 0 if any word matches nothing.
export function scoreEntry(query, entry) {
  const tokens = normalize(query).split(/\s+/).filter(Boolean)
  if (tokens.length === 0) return 0
  let total = 0
  for (const token of tokens) {
    const score = scoreToken(token, entry)
    if (score === 0) return 0
    total += score
  }
  return total
}

export function search(query, entries, limit = 8) {
  return entries
    .map((entry) => ({ entry, score: scoreEntry(query, entry) }))
    .filter((hit) => hit.score > 0)
    .sort((a, b) => b.score - a.score || a.entry.name.length - b.entry.name.length)
    .slice(0, limit)
    .map((hit) => hit.entry.achievement)
}

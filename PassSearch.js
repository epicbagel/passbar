// Ranking for the entry list. Kept out of the QML so it can be exercised
// directly with node (see test.js) — the overlay is otherwise only reachable
// by opening it and typing.

var LIMIT = 500

// One store line ("github.com/work") into the shape the list renders and
// scores against. Splitting once here keeps the hot filter loop free of
// string surgery.
function parseEntries(raw) {
  var lines = String(raw || "").split("\n")
  var out = []

  for (var i = 0; i < lines.length; i++) {
    var path = lines[i].trim()
    if (!path) continue

    var cut = path.lastIndexOf("/")
    out.push({
      path: path,
      name: cut >= 0 ? path.substring(cut + 1) : path,
      folder: cut >= 0 ? path.substring(0, cut) : "",
      lowerPath: path.toLowerCase(),
      lowerName: (cut >= 0 ? path.substring(cut + 1) : path).toLowerCase()
    })
  }

  return out
}

function normalizedQuery(query) {
  return String(query || "").trim().toLowerCase()
}

// Characters of `needle` in order but not necessarily adjacent, so "ghb"
// finds "github.com". Returns the span consumed, or -1 for no match; a
// tighter span means the letters landed closer together, which is the
// better match.
function subsequenceSpan(haystack, needle) {
  var start = -1
  var at = 0

  for (var i = 0; i < needle.length; i++) {
    at = haystack.indexOf(needle.charAt(i), at)
    if (at < 0) return -1
    if (start < 0) start = at
    at++
  }

  return at - start
}

// Higher is better; 0 means the entry does not match at all. The tiers are
// ordered by how much of the query the user had to type to be sure of what
// they were pointing at: a name prefix is unambiguous, a scattered
// subsequence across the full path is a guess.
function scoreEntry(entry, needle) {
  if (!needle) return 1

  if (entry.lowerName.indexOf(needle) === 0) return 1000 - entry.lowerName.length
  if (entry.lowerName.indexOf(needle) > 0) return 800 - entry.lowerName.length
  if (entry.lowerPath.indexOf(needle) >= 0) return 600 - entry.lowerPath.length

  var nameSpan = subsequenceSpan(entry.lowerName, needle)
  if (nameSpan >= 0) return Math.max(1, 400 - nameSpan)

  var pathSpan = subsequenceSpan(entry.lowerPath, needle)
  if (pathSpan >= 0) return Math.max(1, 200 - pathSpan)

  return 0
}

// Recently copied entries float up, but only enough to win ties and near
// ties — never enough to outrank a better textual match, or typing the name
// of a rarely used entry would keep surfacing yesterday's.
function recencyBonus(recents, path) {
  if (!Array.isArray(recents)) return 0
  var at = recents.indexOf(path)
  return at < 0 ? 0 : Math.max(1, 60 - at * 4)
}

function filterEntries(entries, query, recents, limit) {
  var values = Array.isArray(entries) ? entries : []
  var needle = normalizedQuery(query)
  var max = limit === undefined || limit === null ? LIMIT : Number(limit)
  if (isNaN(max) || max < 0) max = LIMIT

  var scored = []

  for (var i = 0; i < values.length; i++) {
    var entry = values[i]
    var score = scoreEntry(entry, needle)
    if (score <= 0) continue
    scored.push({ entry: entry, score: score + recencyBonus(recents, entry.path), order: i })
  }

  // Ties fall back to the store's own sorted order so the list never
  // reshuffles between keystrokes that don't change the ranking.
  scored.sort(function(a, b) {
    if (b.score !== a.score) return b.score - a.score
    return a.order - b.order
  })

  var out = []
  for (var j = 0; j < scored.length && out.length < max; j++) out.push(scored[j].entry)
  return out
}

// Most recent first, no duplicates, bounded so the state file can't grow
// without limit.
function addRecent(recents, path, limit) {
  var max = limit === undefined || limit === null ? 20 : Number(limit)
  var out = [String(path)]
  var values = Array.isArray(recents) ? recents : []

  for (var i = 0; i < values.length && out.length < max; i++) {
    if (values[i] !== path) out.push(values[i])
  }

  return out
}

function parseRecents(raw) {
  try {
    var data = JSON.parse(String(raw || ""))
    if (!Array.isArray(data)) return []
    return data.filter(function(item) { return typeof item === "string" && item })
  } catch (e) {
    return []
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    parseEntries: parseEntries,
    normalizedQuery: normalizedQuery,
    subsequenceSpan: subsequenceSpan,
    scoreEntry: scoreEntry,
    filterEntries: filterEntries,
    addRecent: addRecent,
    parseRecents: parseRecents
  }
}

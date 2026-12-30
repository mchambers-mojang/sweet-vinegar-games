import Database from 'better-sqlite3';
import * as fs from 'fs';
import * as path from 'path';

export const DEFAULT_DB_PATH = process.env.DB_PATH ?? '/home/data/vinegar.db';

const VALID_JOURNAL_MODES = ['DELETE', 'TRUNCATE', 'PERSIST', 'MEMORY', 'WAL', 'OFF'] as const;
type JournalMode = typeof VALID_JOURNAL_MODES[number];

function resolveJournalMode(): JournalMode {
  const raw = (process.env.SQLITE_JOURNAL_MODE ?? 'WAL').toUpperCase();
  if ((VALID_JOURNAL_MODES as readonly string[]).includes(raw)) return raw as JournalMode;
  process.stderr.write(`[WARNING] Unknown SQLITE_JOURNAL_MODE="${raw}"; falling back to WAL. Valid modes: DELETE, TRUNCATE, PERSIST, MEMORY, WAL, OFF.\n`);
  return 'WAL';
}

export const JOURNAL_MODE: JournalMode = resolveJournalMode();

/**
 * Returns true when dir resides on a different block device than its parent —
 * a reliable proxy for "this is a real mount point" on Linux.
 */
export function isMountPoint(dir: string): boolean {
  try {
    return fs.statSync(dir).dev !== fs.statSync(path.dirname(dir)).dev;
  } catch {
    return false;
  }
}

export interface PlayerProfile {
  device_id: string;
  display_name: string;
  visible: number;
  created_at: string;
}

export interface BoardConfigEntry {
  sort: 'asc' | 'desc';
  min: number;
  max: number;
}

export const BOARD_CONFIG: Record<string, BoardConfigEntry> = {
  'sudoku:easy':                  { sort: 'asc',  min: 10,  max: 7200   },
  'sudoku:medium':                { sort: 'asc',  min: 15,  max: 7200   },
  'sudoku:hard':                  { sort: 'asc',  min: 30,  max: 7200   },
  'sudoku:expert':                { sort: 'asc',  min: 60,  max: 7200   },
  'sudoku:evil':                  { sort: 'asc',  min: 90,  max: 7200   },
  'sudoku:antiknight_easy':       { sort: 'asc',  min: 10,  max: 7200   },
  'sudoku:antiknight_medium':     { sort: 'asc',  min: 15,  max: 7200   },
  'sudoku:antiknight_hard':       { sort: 'asc',  min: 30,  max: 7200   },
  'sudoku:antiknight_expert':     { sort: 'asc',  min: 60,  max: 7200   },
  'sudoku:antiking_easy':         { sort: 'asc',  min: 10,  max: 7200   },
  'sudoku:antiking_medium':       { sort: 'asc',  min: 15,  max: 7200   },
  'sudoku:antiking_hard':         { sort: 'asc',  min: 30,  max: 7200   },
  'sudoku:antiking_expert':       { sort: 'asc',  min: 60,  max: 7200   },
  'sudoku:killer_easy':           { sort: 'asc',  min: 30,  max: 7200   },
  'sudoku:killer_medium':         { sort: 'asc',  min: 60,  max: 7200   },
  'sudoku:killer_hard':           { sort: 'asc',  min: 90,  max: 7200   },
  'sudoku:killer_expert':         { sort: 'asc',  min: 120, max: 7200   },
  'sudoku:mini':                  { sort: 'asc',  min: 5,   max: 3600   },
  'shikaku:5':            { sort: 'asc',  min: 3,   max: 3600   },
  'shikaku:7':            { sort: 'asc',  min: 5,   max: 3600   },
  'shikaku:8':            { sort: 'asc',  min: 8,   max: 3600   },
  'shikaku:10':           { sort: 'asc',  min: 10,  max: 3600   },
  'shikaku:12':           { sort: 'asc',  min: 15,  max: 3600   },
  'shikaku:15':           { sort: 'asc',  min: 20,  max: 3600   },
  'shikaku:shapes_5':     { sort: 'asc',  min: 3,   max: 3600   },
  'shikaku:shapes_7':     { sort: 'asc',  min: 5,   max: 3600   },
  'shikaku:shapes_8':     { sort: 'asc',  min: 8,   max: 3600   },
  'shikaku:shapes_10':    { sort: 'asc',  min: 10,  max: 3600   },
  'shikaku:shapes_12':    { sort: 'asc',  min: 15,  max: 3600   },
  'shikaku:shapes_15':    { sort: 'asc',  min: 20,  max: 3600   },
  'shikaku:perimeter_5':  { sort: 'asc',  min: 3,   max: 3600   },
  'shikaku:perimeter_7':  { sort: 'asc',  min: 5,   max: 3600   },
  'shikaku:perimeter_8':  { sort: 'asc',  min: 8,   max: 3600   },
  'shikaku:perimeter_10': { sort: 'asc',  min: 10,  max: 3600   },
  'shikaku:perimeter_12': { sort: 'asc',  min: 15,  max: 3600   },
  'shikaku:perimeter_15': { sort: 'asc',  min: 20,  max: 3600   },
  'crown_grid:easy':      { sort: 'asc',  min: 3,   max: 3600   },
  'crown_grid:medium':    { sort: 'asc',  min: 5,   max: 3600   },
  'crown_grid:hard':      { sort: 'asc',  min: 8,   max: 3600   },
  'crown_grid:expert':    { sort: 'asc',  min: 12,  max: 3600   },
  'crown_grid:master':    { sort: 'asc',  min: 15,  max: 3600   },
  'crown_grid:double_easy':   { sort: 'asc', min: 8,  max: 3600 },
  'crown_grid:double_medium': { sort: 'asc', min: 12, max: 3600 },
  'crown_grid:double_hard':   { sort: 'asc', min: 15, max: 3600 },
  'charge_grid:easy':     { sort: 'asc',  min: 2,   max: 3600   },
  'charge_grid:medium':   { sort: 'asc',  min: 4,   max: 3600   },
  'charge_grid:hard':     { sort: 'asc',  min: 6,   max: 3600   },
  'bridges:starter':      { sort: 'asc',  min: 2,   max: 3600   },
  'bridges:challenge':    { sort: 'asc',  min: 4,   max: 3600   },
  'bridges:hard':         { sort: 'asc',  min: 8,   max: 3600   },
  'bridges:expert':       { sort: 'asc',  min: 12,  max: 3600   },
  'slitherlink:starter':  { sort: 'asc',  min: 2,   max: 3600   },
  'slitherlink:challenge': { sort: 'asc', min: 4,   max: 3600   },
  'slitherlink:hard':     { sort: 'asc',  min: 8,   max: 3600   },
  'slitherlink:expert':   { sort: 'asc',  min: 12,  max: 3600   },
  'skyscrapers:starter':  { sort: 'asc',  min: 2,   max: 3600   },
  'skyscrapers:challenge': { sort: 'asc', min: 4,   max: 3600   },
  'skyscrapers:hard':     { sort: 'asc',  min: 8,   max: 3600   },
  'calcudoku:4':          { sort: 'asc',  min: 2,   max: 3600   },
  'calcudoku:5':          { sort: 'asc',  min: 4,   max: 3600   },
  'calcudoku:6':          { sort: 'asc',  min: 6,   max: 3600   },
  'calcudoku:7':          { sort: 'asc',  min: 10,  max: 3600   },
  'eclipse_grid:4':       { sort: 'asc',  min: 2,   max: 3600   },
  'eclipse_grid:6':       { sort: 'asc',  min: 4,   max: 3600   },
  'eclipse_grid:8':       { sort: 'asc',  min: 8,   max: 3600   },
  'eclipse_grid:10':      { sort: 'asc',  min: 12,  max: 3600   },
  'number_path:easy':     { sort: 'asc',  min: 2,   max: 3600   },
  'number_path:medium':   { sort: 'asc',  min: 4,   max: 3600   },
  'number_path:hard':     { sort: 'asc',  min: 6,   max: 3600   },
  'number_path:expert':   { sort: 'asc',  min: 8,   max: 3600   },
  'akari:5':              { sort: 'asc',  min: 2,   max: 3600   },
  'akari:7':              { sort: 'asc',  min: 4,   max: 3600   },
  'akari:9':              { sort: 'asc',  min: 8,   max: 3600   },
  'akari:11':             { sort: 'asc',  min: 12,  max: 3600   },
  'akari:13':             { sort: 'asc',  min: 16,  max: 3600   },
  'islands:5':            { sort: 'asc',  min: 2,   max: 3600   },
  'islands:7':            { sort: 'asc',  min: 4,   max: 3600   },
  'islands:9':            { sort: 'asc',  min: 8,   max: 3600   },
  'tents:5':              { sort: 'asc',  min: 2,   max: 3600   },
  'tents:7':              { sort: 'asc',  min: 4,   max: 3600   },
  'tents:9':              { sort: 'asc',  min: 8,   max: 3600   },
  'harbor:5':             { sort: 'asc',  min: 2,   max: 3600   },
  'harbor:7':             { sort: 'asc',  min: 4,   max: 3600   },
  'harbor:9':             { sort: 'asc',  min: 8,   max: 3600   },
  'harbor:10':            { sort: 'asc',  min: 10,  max: 3600   },
  // The clock starts on the first move. Two mirror taps or one continuous drag can finish a board.
  'crosslights:starter':   { sort: 'asc', min: 0.1,  max: 3600 },
  'crosslights:tricky':    { sort: 'asc', min: 0.2,  max: 3600 },
  'crosslights:challenge': { sort: 'asc', min: 0.3,  max: 3600 },
  'crosslights:detours':   { sort: 'asc', min: 0.5,  max: 3600 },
  'crosslights:expert':    { sort: 'asc', min: 0.6,  max: 3600 },
  'crosslights:master':    { sort: 'asc', min: 0.7,  max: 3600 },
  'crosslights:classic_hard':      { sort: 'asc', min: 0.4, max: 3600 },
  'crosslights:classic_expert':    { sort: 'asc', min: 0.5, max: 3600 },
  'crosslights:classic_master':    { sort: 'asc', min: 0.6, max: 3600 },
  'crosslights:detours_challenge': { sort: 'asc', min: 0.4, max: 3600 },
  'parcel_post:starter':   { sort: 'asc', min: 0.25, max: 3600 },
  'parcel_post:tricky':    { sort: 'asc', min: 0.5,  max: 3600 },
  'parcel_post:challenge': { sort: 'asc', min: 0.75, max: 3600 },
  'parcel_post:hard':      { sort: 'asc', min: 1,    max: 3600 },
  'parcel_post:expert':    { sort: 'asc', min: 1.25, max: 3600 },
  'aquarium:5':           { sort: 'asc',  min: 2,   max: 3600   },
  'aquarium:7':           { sort: 'asc',  min: 4,   max: 3600   },
  'aquarium:9':           { sort: 'asc',  min: 8,   max: 3600   },
  'aquarium:11':          { sort: 'asc',  min: 12,  max: 3600   },
  'domino_weave:6':       { sort: 'asc',  min: 2,   max: 3600   },
  'domino_weave:7':       { sort: 'asc',  min: 4,   max: 3600   },
  'domino_weave:8':       { sort: 'asc',  min: 6,   max: 3600   },
  'domino_weave:9':       { sort: 'asc',  min: 8,   max: 3600   },
  'domino_weave:10':      { sort: 'asc',  min: 10,  max: 3600   },
  'domino_weave:11':      { sort: 'asc',  min: 12,  max: 3600   },
  'domino_weave:12':      { sort: 'asc',  min: 14,  max: 3600   },
  'minesweeper:6':        { sort: 'asc',  min: 2,   max: 3600   },
  'minesweeper:9':        { sort: 'asc',  min: 4,   max: 3600   },
  'minesweeper:12':       { sort: 'asc',  min: 8,   max: 3600   },
  'pipes:4':              { sort: 'asc',  min: 2,   max: 3600   },
  'pipes:6':              { sort: 'asc',  min: 4,   max: 3600   },
  'pipes:8':              { sort: 'asc',  min: 8,   max: 3600   },
  'pipes:torus_4':        { sort: 'asc',  min: 2,   max: 3600   },
  'pipes:torus_6':        { sort: 'asc',  min: 4,   max: 3600   },
  'pipes:torus_8':        { sort: 'asc',  min: 8,   max: 3600   },
  'pipes:split_4':        { sort: 'asc',  min: 2,   max: 3600   },
  'pipes:split_6':        { sort: 'asc',  min: 4,   max: 3600   },
  'pipes:split_8':        { sort: 'asc',  min: 8,   max: 3600   },
  'blockudoku:standard':  { sort: 'desc', min: 0,   max: 999999 },
};

// Match the canonical base + extra rule order used by SudokuVariants.
for (const base of ['', 'antiknight_', 'antiking_']) {
  for (const extras of ['x', 'thermo', 'kropki', 'x_thermo', 'x_kropki', 'thermo_kropki', 'x_thermo_kropki']) {
    for (const difficulty of ['easy', 'medium', 'hard', 'expert']) {
      BOARD_CONFIG[`sudoku:${base}${extras}_${difficulty}`] = { ...BOARD_CONFIG[`sudoku:${difficulty}`] };
    }
  }
}

export interface ScoreEntry {
  device_id: string;
  display_name: string;
  value: number;
  puzzle_code: string | null;
  rank: number;
}

export function openDb(dbPath: string): Database.Database {
  const dir = path.dirname(dbPath);
  if (dbPath !== ':memory:' && !fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }

  if (dbPath !== ':memory:' && !isMountPoint(dir)) {
    process.stderr.write(
      `[WARNING] "${dir}" is not a mount point. On Azure App Service, mount an Azure Files ` +
      `share at "${dir}" to prevent data loss on redeploy.\n`
    );
  }

  const db = new Database(dbPath);
  db.pragma(`journal_mode = ${JOURNAL_MODE}`);

  db.exec(`
    CREATE TABLE IF NOT EXISTS players (
      device_id TEXT PRIMARY KEY,
      display_name TEXT NOT NULL,
      visible INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL DEFAULT (datetime('now'))
    )
  `);

  db.exec(`
    CREATE TABLE IF NOT EXISTS scores (
      device_id TEXT NOT NULL,
      game TEXT NOT NULL,
      mode TEXT NOT NULL,
      value REAL NOT NULL,
      puzzle_code TEXT,
      submitted_at TEXT NOT NULL DEFAULT (datetime('now')),
      PRIMARY KEY (device_id, game, mode),
      FOREIGN KEY (device_id) REFERENCES players(device_id)
    )
  `);
  if (!db.prepare("SELECT 1 FROM pragma_table_info('scores') WHERE name = 'puzzle_code'").get()) {
    db.exec('ALTER TABLE scores ADD COLUMN puzzle_code TEXT');
  }

  return db;
}

export function upsertPlayer(
  db: Database.Database,
  device_id: string,
  display_name: string,
  visible: number
): void {
  db.prepare(`
    INSERT INTO players (device_id, display_name, visible)
    VALUES (?, ?, ?)
    ON CONFLICT(device_id) DO UPDATE SET
      display_name = excluded.display_name,
      visible = excluded.visible
  `).run(device_id, display_name, visible);
}

export function getPlayer(
  db: Database.Database,
  device_id: string
): PlayerProfile | undefined {
  return db
    .prepare('SELECT device_id, display_name, visible, created_at FROM players WHERE device_id = ?')
    .get(device_id) as PlayerProfile | undefined;
}

export function upsertScore(
  db: Database.Database,
  device_id: string,
  game: string,
  mode: string,
  value: number,
  puzzleCode: string | null = null
): { accepted: boolean; personal_best: number } {
  const config = BOARD_CONFIG[`${game}:${mode}`];
  const existing = db
    .prepare('SELECT value FROM scores WHERE device_id = ? AND game = ? AND mode = ?')
    .get(device_id, game, mode) as { value: number } | undefined;

  if (existing) {
    const isBetter = config.sort === 'asc' ? value < existing.value : value > existing.value;
    if (isBetter) {
      db.prepare(
        "UPDATE scores SET value = ?, puzzle_code = ?, submitted_at = datetime('now') WHERE device_id = ? AND game = ? AND mode = ?"
      ).run(value, puzzleCode, device_id, game, mode);
      return { accepted: true, personal_best: value };
    }
    return { accepted: false, personal_best: existing.value };
  }

  db.prepare(
    'INSERT INTO scores (device_id, game, mode, value, puzzle_code) VALUES (?, ?, ?, ?, ?)'
  ).run(device_id, game, mode, value, puzzleCode);
  return { accepted: true, personal_best: value };
}

export function deletePlayerScores(
  db: Database.Database,
  device_id: string,
  deleteProfile: boolean = false
): void {
  db.prepare('DELETE FROM scores WHERE device_id = ?').run(device_id);
  if (deleteProfile) {
    db.prepare('DELETE FROM players WHERE device_id = ?').run(device_id);
  }
}

export function deletePlayerScore(
  db: Database.Database,
  device_id: string,
  game: string,
  mode: string
): void {
  db.prepare(
    'DELETE FROM scores WHERE device_id = ? AND game = ? AND mode = ?'
  ).run(device_id, game, mode);
}

export function getLeaderboard(
  db: Database.Database,
  game: string,
  mode: string,
  device_id: string
): { top: ScoreEntry[]; player_rank: number | null; player_score: number | null; player_puzzle_code: string | null } {
  const config = BOARD_CONFIG[`${game}:${mode}`];
  // config.sort is typed 'asc'|'desc'; map to SQL literals for use in the template string
  const sqlOrder: 'ASC' | 'DESC' = config.sort === 'asc' ? 'ASC' : 'DESC';

  const top = db.prepare(`
    SELECT s.device_id, p.display_name, s.value, s.puzzle_code,
      DENSE_RANK() OVER (ORDER BY s.value ${sqlOrder}) AS rank
    FROM scores s
    JOIN players p ON s.device_id = p.device_id
    WHERE s.game = ? AND s.mode = ? AND p.visible = 1
    ORDER BY s.value ${sqlOrder}
    LIMIT 10
  `).all(game, mode) as ScoreEntry[];

  const playerRow = db.prepare(`
    WITH all_ranked AS (
      SELECT device_id, value, puzzle_code,
        DENSE_RANK() OVER (ORDER BY value ${sqlOrder}) AS rank
      FROM scores
      WHERE game = ? AND mode = ?
    )
    SELECT rank, value, puzzle_code FROM all_ranked WHERE device_id = ?
  `).get(game, mode, device_id) as Pick<ScoreEntry, 'rank' | 'value' | 'puzzle_code'> | undefined;

  return {
    top,
    player_rank: playerRow?.rank ?? null,
    player_score: playerRow?.value ?? null,
    player_puzzle_code: playerRow?.puzzle_code ?? null,
  };
}

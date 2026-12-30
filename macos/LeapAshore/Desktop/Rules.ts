import { normalizeEmail, isPlausibleEmail, isSixDigits } from "./lib/auth";
// Compiled at packaging time against the same data rules used by the Next.js pages.
// There is no browser or remote script execution in the application.
import { resolveStaleField, changedFields } from "./lib/sync-conflict";
import * as lib from "./lib/prototype-library";
import { bandFor, provisionalRecord, deadlineNote } from "./lib/add-program";
import { leadProblem, addLead, removeLead } from "./lib/reminders";
import { keyProblem, keyCheckResult, PROVIDERS } from "./lib/model-key";
import cn from "./prototype-fixtures/cn-institutions.json";
import masters from "./prototype-fixtures/cricos-au-masters.json";
import overseas from "./prototype-fixtures/overseas-institutions.json";
import * as overview from "./lib/overview";
import * as map from "./lib/roadmap-map";
import * as materials from "./lib/materials-map";
import * as checklist from "./lib/materials";
import * as documents from "./lib/materials-source";
import * as records from "./lib/application-records";
import * as assess from "./lib/assess";
import * as taxonomy from "./lib/taxonomy";
import * as schools from "./lib/schools";
import * as tiers from "./lib/tiers";
import * as catalog from "./lib/catalog";
import * as programs from "./lib/programs-source";
import * as portfolio from "./lib/portfolio-draft";
import * as advisor from "./lib/advisor-run";
import * as answer from "./lib/advisor-text";
import * as admin from "./lib/admin";
import * as fileRules from "./lib/roadmap-files";
import * as demo from "./lib/demo";
import * as deadlines from "./lib/deadlines";
import { buildRoadmap, DEFAULT_DEFINITION } from "./lib/roadmap";
import { toRoadmapDefinition, toTaskRows } from "./lib/roadmap-source";
import { timelineOf } from "./lib/roadmap-timeline";
import { scheduleBound } from "./lib/roadmap-schedule";
import { toReplacePayload, alreadyStored, taskStatusLabel } from "./lib/roadmap-sync";

function sample(list: any[], today: string) {
  const selected = demo.DEMO_PROGRAM_IDS.map((id) => list.find((p) => p.slug === id)).filter(Boolean);
  const rank = (p: any) =>
    (p.deadlines ?? [])
      .filter((d: any) => d.date >= today)
      .map((d: any) => d.date)
      .sort()[0] || "9999";
  const more = list
    .filter((p) => !demo.DEMO_PROGRAM_IDS.includes(p.slug))
    .sort((a, b) => rank(a).localeCompare(rank(b)) || a.slug.localeCompare(b.slug));
  const items = selected.concat(more);
  const rows = demo.demoRecords(items, today) ?? [];
  const drawn = new Set(rows.map((r) => r.programId));
  const lines =
    materials.demoMaterialRecords(items.filter((p) => drawn.has(p.slug))) ??
    materials.demoMaterialRecords(items) ??
    [];
  return { rows, lines, needsMore: selected.filter((p) => rank(p) !== "9999").length < demo.DEMO_DATED };
}

function plan(today: string, rows: any[], profile: any, wire: any, visitor: boolean) {
  const date = new Date(today + "T00:00:00Z");
  const home = overview.overviewOf(rows, today);
  const def = wire?.phases?.length ? toRoadmapDefinition(wire) : DEFAULT_DEFINITION;
  const tasks = toTaskRows(wire?.tasks);
  const done = tasks.filter((t) => t.status === "completed").map((t) => t.material_key);
  const year = Number(today.slice(0, 4)) + 1;
  const applicant = visitor
    ? { ...assess.EMPTY_PROFILE, intake: year + " S2", targetField: "计算机与数据" }
    : { ...assess.EMPTY_PROFILE, ...profile };
  if (visitor) {
    const outline = timelineOf(buildRoadmap(applicant, [], date, def), date);
    outline.phases.forEach((p, i) => {
      const ids = p.phase.tasks.map((t) => t.materialId);
      const prev = outline.phases[i - 1];
      if (p.planned && p.planned.end <= today) done.push(...ids);
      else if (!prev || (prev.planned && prev.planned.end <= today)) done.push(...ids.slice(0, 1));
    });
  }
  const route = buildRoadmap(applicant, done, date, def);
  const payload = visitor || !wire?.phases?.length ? null : toReplacePayload(def, route, tasks);
  const sync = payload && !alreadyStored(payload, tasks) ? payload : null;
  const line = timelineOf(route, date, visitor ? null : scheduleBound(home.rows));
  const drawing = map.roadmapMap(line, home.rows, today);
  const periods = drawing.stretches.map((s) => ({
    ...s,
    caption: map.stretchLabel(s),
    short: map.stretchWhen(s.phase, today),
    jobs: s.phase.phase.tasks.map((task) => {
      const row = tasks.find((t) => t.material_key === task.materialId);
      return {
        ...task,
        row,
        producesFile: fileRules.producesFile(task.materialId),
        state: row ? taskStatusLabel(row.status) : "",
      };
    }),
  }));
  return {
    sync,
    year,
    tall: map.layoutTall(drawing),
    current: line.current?.id,
    intake: line.anchor,
    drawing: {
      ...drawing,
      stretches: periods,
      lanes: drawing.lanes.map((l) => ({ ...l, when: map.laneWhen(l, today) })),
    },
  };
}

function dashboard(today: string, rows: any[]) {
  const home = overview.overviewOf(rows, today);
  return {
    ...home,
    actions: overview.agentActions(home),
    rows: home.rows.map((r) => ({
      ...r,
      program: overview.programOf(r.record),
      date: r.record.deadline ? overview.dateLabel(r.record.deadline, today) : "",
      materials: checklist.overviewMaterials(r.record),
    })),
  };
}
function board(list: any[], ids: string[], width: number) {
  const m = materials.materialsModel(list, ids.length ? ids : undefined);
  return { ...m, geometry: materials.layoutMap(m, width), horizontal: materials.drawsHorizontally(m, width) };
}
const institutions = lib
  .sortSchools(overseas.institutions)
  .map((s) => ({ ...s, slug: lib.institutionSlug(s) }));
function universityList(rows: any[], query: any = {}) {
  return lib.filterSchools(institutions, query).map((s) => {
    const ids = catalog.universityIdsFor(s, rows);
    const mine = rows.filter((r) => ids.includes(r.id));
    return {
      ...s,
      ids,
      count: mine.reduce((n, r) => n + r.programCount, 0),
      known: mine.reduce((n, r) => n + r.withRequirementsCount, 0),
    };
  });
}
function institutionHits(query: string) {
  return lib
    .searchInstitutions(cn.institutions, query.trim().slice(0, 100))
    .slice(0, 8)
    .map((s) => {
      const tier = lib.institutionTier(s);
      return { ...s, tier: tier === "其他" ? "双非" : tier };
    });
}
function evaluatePrograms(profile: any, rows: any[]) {
  return tiers.tierPrograms(
    assess.toApplicant(profile),
    rows.map(programs.toProgramView),
    profile.targetField,
  );
}
const methods: any = {
  normalizeEmail,
  isPlausibleEmail,
  isSixDigits,
  resolveStaleField,
  changedFields,
  ...lib,
  universityList,
  institutionHits,
  evaluatePrograms,
  bandFor,
  provisionalRecord,
  deadlineNote,
  leadProblem,
  addLead,
  removeLead,
  keyProblem,
  keyCheckResult,
  course: (id: string) => catalog.cricosFacts(id, masters.courses),
  fieldsOf: (rows: any[]) => catalog.programColumns(rows, masters.courses),
  programViews: (rows: any[]) => rows.map(programs.toProgramView),
  hits: (rows: any[], q: string, scope: any, universities: any[]) =>
    catalog.programsAcrossSchools(
      rows.map(programs.toProgramView),
      q,
      lib.sortSchools(lib.filterSchools(institutions, scope)),
      universities,
    ),

  sample,
  plan,
  dashboard,
  board,
  deadlineLabel: records.deadlineLabel,
  differsFromForm: records.differsFromForm,
  constants: () => ({
    demo: demo.DEMO_PROGRAM_IDS,
    providers: demo.DEMO_SCHOOL_IDS,
    regions: lib.schoolRegions,
    bands: lib.schoolQsRanges,
    gaps: admin.GAP_REASON_LABEL,
    models: PROVIDERS,
    kinds: documents.KIND_OPTIONS,
    statuses: records.RECORD_STATUSES,
    empty: assess.EMPTY_PROFILE,
    tests: assess.ENGLISH_TESTS,
    domestic: schools.DOMESTIC_TIER_OPTIONS,
    overseas: schools.OVERSEAS_BAND_OPTIONS,
    ...taxonomy,
  }),
  ...overview,
  ...checklist,
  ...documents,
  ...assess,
  ...schools,
  ...tiers,
  ...catalog,
  ...programs,
  ...portfolio,
  verifiedMark: taxonomy.verifiedMark,
  ...advisor,
  ...answer,
  ...deadlines,
  ...admin,
};
export function run(method: string, input: string) {
  try {
    if (!Object.hasOwn(methods, method) || typeof methods[method] !== "function")
      throw new Error("Unknown local rule " + method);
    const result = methods[method](...JSON.parse(input));
    return JSON.stringify({ data: result ?? null }, (_, v) =>
      v instanceof Map ? Object.fromEntries(v) : v instanceof Set ? Array.from(v) : v,
    );
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
}

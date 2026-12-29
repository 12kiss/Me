// Les écrans de l'école pour colombeapp.com, pris dans la vraie application, avec des données d'exemple.
// Une touche ratée arrête tout : le site ne montre jamais un écran pour un autre.
import { mkdir } from 'node:fs/promises';
import { open, browser, server, tables, rpc, uid, school, me, ago } from '../apercu/scene.mjs';

const out = 'build/ecrans'; await mkdir(out, { recursive: true }); process.env.THEME = 'nuit';
const shot = async (p, name, wait = 1500) => { await p.waitForTimeout(wait); await p.screenshot({ path: `${out}/e-${name}.png` }); console.log('ECRAN', name); };
const touche = async (p, nom) => { const b = p.locator('flt-semantics').getByText(nom).or(p.getByRole('button', { name: nom })).last(); await b.scrollIntoViewIfNeeded({ timeout: 8000 }); await b.click({ timeout: 8000, force: true }); await p.waitForTimeout(1500); };
const ouvre = async role => { tables.school_memberships[0].role = role; const p = await open(430, 900, true, 1.4); await p.mouse.click(300, 850); await p.waitForTimeout(3000); await p.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click()); await p.waitForTimeout(800); return p; };
const page = async (role, name, ...touches) => { const p = await ouvre(role); for (const t of touches) await (typeof t === 'function' ? t(p) : touche(p, t)); await shot(p, name); await p.close(); };

const K = uid(52), T = uid(200), noms = ['Amani', 'Baraka', 'Chance', 'Divine', 'Espoir', 'Furaha', 'Grâce'].map(n => n + ' Exemple'), pupils = noms.map((name, i) => ({ id: uid(210 + i), name }));
tables.school_photos = [{ student_id: me, path: 'x' }]; tables.school_enrollments = [{ school_id: school, class_id: K, user_id: me }];
rpc.colombe_school_people = { manage: true, admin: false, people: [...pupils.map((p, i) => ({ ...p, role: 'student', account: i % 3 === 0, number: `26-000${i + 1}`, sex: i % 2 ? 'F' : 'M', born_on: '2014-03-0' + (i + 1), classes: [K] })), { id: me, name: 'David Exemple', role: 'student', account: true, number: '26-0008', classes: [K] }, { id: uid(12), name: 'Prof. Samuel', role: 'teacher', account: true, classes: [] }] };
rpc.colombe_school_desk = { admin: false, today: ago(0).slice(0, 10), teachers: [], terms: [{ id: T, name: 'Trimestre 2', year_id: uid(201), starts_on: ago(20000).slice(0, 10), ends_on: ago(-90000).slice(0, 10), closed_at: null }], classes: [{ id: K, name: '6e A', year_id: uid(201), year: '2026-2027', current: true, head: 'Prof. Samuel', results: true, roll: true, called: false, pupils: 7, subjects: [{ id: uid(61), name: 'Maths' }] }] };
rpc.colombe_roll = { taken_at: null, off: null, pupils: pupils.map((p, i) => ({ ...p, status: ['present', 'present', 'late', 'present', 'absent', 'present', 'present'][i], reason: null, justified: false })) };
const cours = [['Maths', 'Prof. Samuel', '07:30', '08:20', 'Salle 1'], ['Français', 'Mme Nadia', '08:20', '09:10', 'Salle 1'], ['Physique', 'Prof. Samuel', '09:30', '10:20', 'Labo'], ['Biologie', 'Mme Nadia', '10:20', '11:10', 'Labo'], ['Histoire', 'M. Patrick', '11:10', '12:00', 'Salle 1']];
rpc.colombe_timetable = { manage: false, today: 2, classes: [{ id: K, name: '6e A' }], choices: [], slots: [1, 2, 3, 4, 5, 6].flatMap(d => cours.map((_, i) => { const [subject, teacher] = cours[(i + d) % 5], [, , starts, ends, room] = cours[i]; return { id: uid(400 + d * 10 + i), class_id: K, class: '6e A', subject_id: uid(61), subject, teacher_id: uid(12), teacher, weekday: d, starts, ends, room }; })) };
const move = (n, kind, label, amount, method, days) => ({ id: uid(700 + n), kind, label, amount, currency: 'USD', method, day: ago(1440 * days).slice(0, 10), can_cancel: false });
rpc.colombe_finance = { admin: false, currencies: [{ currency: 'USD', cash: 1240, fees: 860, income: 50, expense: 135, salary: 400, left: 2150, late: 640, late_pupils: 12, discount: 90 }], count: 5, moves: [move(1, 'fee', 'Minerval T2 · Amani Exemple', 50, 'mobile', 1), move(2, 'expense', 'Craies et cahiers', 35, 'cash', 2), move(3, 'income', 'Don d’un ancien élève', 50, 'cash', 6), move(4, 'expense', 'Eau et électricité', 100, 'cash', 9)] };
rpc.colombe_school_stats = { year: '2026-2027', term: 'Trimestre 1', pupils: { all: 312, girls: 158, boys: 154, parents: 201 }, staff: 19, homework: { given: 24, copies: 540, waiting: 12 }, classes: [['6e A', 38, 94.2, 63.5, 82], ['6e B', 36, 91, 58, 71], ['5e', 41, 88.6, 61.2, 76]].map(([name, pupils, presence, average, passed]) => ({ name, pupils, girls: 19, presence, average, passed })), weeks: [4, 3, 2, 1].map((w, i) => ({ week: ago(1440 * 7 * w).slice(0, 10), presence: [92, 90.5, 87, 93][i] })), subjects: [], fees: [] };
rpc.colombe_year_end = { class: '6e A', year: '2026-2027', admin: false, decide: true, published: false, terms: [{ id: 'a', name: 'T1' }, { id: 'b', name: 'T2' }, { id: 'c', name: 'T3' }], next: [], pupils: [['Amani Exemple', 78.4, 'passed'], ['Baraka Exemple', 61, 'passed'], ['Chance Exemple', 48.5, 'deliberated'], ['Divine Exemple', 37.25, null]].map(([name, percent, decision], i) => ({ id: uid(500 + i), name, percent, rank: i + 1, class_size: 4, terms: { a: percent - 2, b: percent, c: percent + 2 }, decision, note: i === 2 ? 'Bons progrès au dernier trimestre' : '' })) };
const lines = [['Mathématiques', 34, 40, 66, 80, 'Continue ainsi'], ['Français', 13, 20, 25.5, 40, ''], ['Sciences', 15, 20, 31, 40, 'Très curieux en classe'], ['Géographie', 12, 20, 25, 40, '']].map(([subject, w, wm, e, em, remark], i) => ({ report_id: uid(230), subject_id: uid(240 + i), position: i, subject, teacher: 'Prof. Exemple', work_score: w, work_max: wm, exam_score: e, exam_max: em, total: w + e, total_max: wm + em, percent: Math.round((w + e) / (wm + em) * 1e4) / 100, class_percent: 58.4, remark }));
tables.school_terms = [{ id: T, school_id: school, name: 'Trimestre 2' }]; tables.school_report_lines = lines;
tables.school_report_cards = [{ id: uid(230), school_id: school, class_id: K, student_id: me, term_id: T, published: true, summary: 'Points obtenus : 221,5 / 300 · Moyenne : 73,83 % · Place : 3 / 34 · Mention : Bien', percent: 73.83, rank: 3, class_size: 34, conduct: 'TB', remark: 'Élève sérieux et ponctuel.', validated_at: ago(2000) }];
rpc.colombe_student_marks = [];
const devoir = tables.school_items.find(i => i.title === 'Fractions');
rpc.colombe_quiz = { id: devoir.id, title: 'Quiz : l’Ituri', body: 'Réponds sans ton livre.', teacher: false, max: 6, count: 3, left: 1, over: false, done: false, minutes: 10, started_at: new Date(Date.now()).toISOString(), now: new Date().toISOString(), copies: [], questions: [['one', 'Quel est le chef-lieu de l’Ituri ?', ['Bunia', 'Kisangani', 'Goma']], ['many', 'Quels lacs touchent la RDC ?', ['Albert', 'Tanganyika', 'Tchad']], ['text', 'Combien de provinces compte la RDC ?', []]].map(([kind, body, choices], i) => ({ id: uid(601 + i), kind, body, choices, points: 2, answer: null, given: null, right: false, why: '' })) };
rpc.colombe_courses = [{ id: uid(72), school_id: school, class_id: K, subject_id: uid(61), title: 'Algorithmique', about: 'Comprendre un problème, l’écrire en étapes, puis le vérifier.', credits: 6, published: true, lessons: 4, done: 2, unread: 0 }]; rpc.colombe_course_people = [];
const lesson = (n, title, position, minutes, done, more = {}) => ({ id: uid(n), title, position, minutes, published: true, body: 'Une variable est une boîte qui porte un nom.', resource_url: null, object_path: null, audio_path: null, school_lesson_progress: done ? [{ student_id: me }] : [], ...more });
tables.school_modules = [{ id: uid(75), course_id: uid(72), title: 'Les bases', position: 0, school_lessons: [lesson(80, 'Les variables', 0, 12, true, { audio_path: 'a/b/c/1_l.m4a', audio_ms: 420000 }), lesson(81, 'Les conditions', 1, 15, true)] }, { id: uid(76), course_id: uid(72), title: 'Répéter', position: 1, school_lessons: [lesson(82, 'Les boucles', 0, 20, false), lesson(83, 'Exercices guidés', 1, 30, false)] }];
rpc.colombe_forum = [['Comment trier une liste ?', 'Amina', 3, true], ['Différence entre pile et file ?', 'Baraka', 1, false], ['Qui a compris l’exercice 4 ?', 'Chance', 2, true]].map(([title, author, answers, solved], i) => ({ id: uid(830 + i), title, author, answers, solved, created_at: ago(300 * (i + 1)) }));
tables.school_items.push({ id: uid(310), school_id: school, kind: 'announcement', title: 'Rentrée le 5 janvier', body: 'Les cours reprennent à 7 h 30.', published: true, created_at: ago(300) }, { id: uid(311), school_id: school, kind: 'announcement', title: 'Réunion des parents samedi', body: '', published: true, created_at: ago(3000) }, { id: uid(312), school_id: school, class_id: K, subject_id: uid(61), kind: 'resource', title: 'Formulaire de géométrie', published: true, created_at: ago(500) });
rpc.colombe_credit_record = { name: 'David Exemple', credits: 21, validated: 15, average: 12.4, rows: [['Algorithmique', 6, 14], ['Analyse', 6, 8.5], ['Architecture', 5, 13], ['Français', 4, 12.5]].map(([title, credits, score]) => ({ title, year: '2026-2027', credits, score, validated: score >= 10, session: 'first' })) };

await page('secretary', 'registre', 'Élèves et personnel');
await page('secretary', 'papiers', 'Documents');
await page('teacher', 'appel', 'Faire l’appel');
await page('cashier', 'finances', 'Finances');
const bas = async p => { await p.mouse.move(200, 500); await p.mouse.wheel(0, 900); await p.waitForTimeout(900); };
await page('prefect', 'chiffres', bas, 'Statistiques');
await page('prefect', 'annee', bas, 'Fin d’année');
await page('student', 'horaire', 'Mon emploi du temps');
await page('student', 'bulletin', 'Bulletin', p => p.waitForTimeout(1500));
await page('student', 'fil', 'Fil de l’école');
// Une carte de cours et les onglets n'ont pas de nom seul : on touche leur place.
const place = (x, y) => async p => { await p.mouse.click(x, y); await p.waitForTimeout(2000); };
await page('student', 'module', 'Cours et modules', place(215, 310));
await page('student', 'question', 'Cours et modules', place(215, 310), place(410, 82));
devoir.quiz = true; await page('student', 'quiz', 'Devoirs', 'Maths · Fractions');
tables.schools = [{ ...tables.schools[0], name: 'Université Exemple', levels: ['university'] }];
await page('student', 'credits', 'Mon parcours', place(203, 79));
tables.schools = [{ ...tables.schools[0], name: 'Institut Exemple', levels: ['secondary'] }];
tables.school_parent_links = [{ id: uid(330), school_id: school, parent_id: me, student_id: uid(11), child_name: 'Amina', relation: 'father', status: 'accepted' }]; tables.school_enrollments = [{ school_id: school, class_id: K, user_id: uid(11) }];
tables.school_attendance.push(...Array.from({ length: 16 }, (_, i) => ({ school_id: school, class_id: K, student_id: uid(11), day: ago(1440 * i).slice(0, 10), status: i === 4 ? 'absent' : 'present' })));
await page('parent', 'parent');
await browser.close(); server.close();

# Redmine Time Entry Instructions

## Loading hours

When asked to load hours for a project:

1. **Check for existing entries first** to avoid duplicates:
   `GET /time_entries.json?user_id=<id>&from=<date>&to=<date>`

2. **Working days only** — Monday through Friday, skip weekends.

3. **Standard model** — 8 hours per working day unless specified otherwise.

4. **Confirm before bulk operations** — When creating more than 3 entries, show
   the user a summary (dates, hours, issue, total) and wait for confirmation.

5. **Create in parallel** — Once confirmed, fire all POST requests simultaneously.

## Time entry fields

- `issue_id`: Redmine issue to log against
- `spent_on`: Date as `YYYY-MM-DD`
- `hours`: Decimal number (e.g. `8.0`)
- `activity_id`: Activity type (13 = Investigación)
- `comments`: Brief description of the work done

## After loading hours

Once the time entries are created, always prepare the following email report for
the user to send to {{RRHH_EMAIL}}. Use the actual dates and totals
from the entries just loaded.

---

**Para:** {{RRHH_EMAIL}}
**Asunto:** Imputación de horas — [Month] [Year]

Hola,

Les envío la imputación de horas correspondiente al mes de [month] [year].

**Período:** [start date] — [end date]
**Proyecto:** [project name]

| Semana | Días | Horas |
|--------|------|-------|
[one row per week]
| **Total** | **[N] días hábiles** | **[total] hs** |

Quedo a disposición ante cualquier consulta.

Saludos

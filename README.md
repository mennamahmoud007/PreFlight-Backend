# PreFlight Backend

PreFlight helps founders pressure-test a startup idea before they spend significant time and money building it. This repository contains the Laravel API that stores project ideas, coordinates structured evaluations with Google Gemini, and returns project-specific analysis, next steps, and pitch content to the frontend.

| Repository | Link |
| --- | --- |
| Backend | (https://github.com/mennamahmoud007/PreFlight) |
| Frontend | (https://github.com/mennamahmoud007/PreFlight-Frontend)|
| Live Demo | (https://preflightt-aii.vercel.app)|

## Project Overview

An early idea can sound promising while hiding unanswered questions about the problem, customer, feasibility, or differentiation. PreFlight turns those questions into an iterative validation workflow rather than asking founders to rely on intuition alone.

The backend is the system of record for a founder's project and the generated artifacts associated with it. It exposes a JSON API for project management, calls Gemini for structured evaluations, persists the results, and lets the frontend retrieve and refine the resulting analysis, improvement actions, and pitch sections.

The backend currently uses a device identifier rather than registered user accounts. The frontend must retain and send that identifier on each API request; it is not an account, password, or independently authenticated login session.

## The Problem & Our Approach

Validating an idea before development can reveal weak assumptions while changes are still inexpensive. PreFlight makes that early work more concrete by organizing feedback into scores, written analysis, risks, questions, assumptions, suggested actions, and a draft pitch.

The implemented workflow is:

1. Create a project with its name, description, target audience, and industry.
2. Request a Gemini analysis of the idea, including five dimension scores and an overall score.
3. Optionally request a stress test that surfaces a primary concern, critical questions, assumptions, and an overall risk level.
4. Generate improvement suggestions and mark each suggestion as pending or applied.
5. Generate a pitch from the project, analysis, and applied improvements; edit or regenerate individual sections.

The evaluation prompts ask Gemini to avoid unsupported market facts, and the API requests JSON output against response schemas. The results are still model-generated guidance, not independently verified market research or a guarantee of startup success.

## Architecture & Technology Stack

### Stack

| Area | Technology |
| --- | --- |
| Backend framework | Laravel 13 |
| Language/runtime | PHP `^8.3`; CI runs PHP 8.5 |
| Persistence | Eloquent ORM; SQLite is the configured local default, with MySQL, MariaDB, PostgreSQL, and SQL Server connections available in Laravel configuration |
| AI provider | Google Gemini `generateContent` API, called through Laravel's HTTP client |
| API responses | Laravel JSON resources |
| Frontend asset tooling | Vite 8 and `laravel-vite-plugin`; Node.js is used by the CI setup/build script |
| Tests | Pest 5 / PHPUnit |
| Container runtime | FrankenPHP with Caddy; the Docker image uses PHP 8.4 |

The API routes are registered in `routes/api.php` and share the `device` middleware alias configured in `bootstrap/app.php`. Controllers scope project access to the request's device ID, delegate model-specific prompts and Gemini calls to `GeminiService`, persist successful results with Eloquent, and shape JSON output through resources.


```

Generation is synchronous: a request waits for Gemini, then the controller saves and returns the result. The code does not dispatch these AI operations to a queue.

## Core Features

### Device-based project access

Every route in `routes/api.php` requires the `X-Device-ID` request header. `IdentifyDevice` rejects a missing header or a value that is not a UUID with HTTP 400, then makes the validated value available to the controller. Project queries are filtered by that identifier; nested pitch sections and improvements are then fetched through the scoped project relationship.

There is no device-registration endpoint and the backend does not issue or rotate device IDs. The frontend needs to generate a UUID, persist it locally, and reuse it for subsequent requests. Keeping the same value allows the API to find that device's projects after individual requests or page reloads; losing it means the backend has no account-recovery mechanism to reconnect the projects. Treat the ID as sensitive: anyone who obtains it can make requests in that device's scope. This mechanism is convenient identification, not strong user authentication.

Laravel Sanctum is installed and configured as a dependency, but the current API routes use the custom device middleware, not Sanctum authentication. There are no user/account models or account routes in the current schema.

### Gemini evaluations and generated content

`app/Services/GeminiService.php` contains the prompts, response JSON schemas, provider call, and response parsing used for:

- **Analysis:** problem, target, value, feasibility, differentiation, and overall scores (requested as integers from 0–100), plus a summary, strengths, weaknesses, and risks.
- **Stress test:** primary concern, critical questions, assumptions, and a `low`, `medium`, or `high` risk level.
- **Improvements:** a weakness, opportunity, explanation of why it matters, and a suggested action for each item.
- **Pitch:** eight sections (`problem`, `solution`, `target_audience`, `value_proposition`, `core_features`, `business_model`, `competitive_advantage`, and `go_to_market`).
- **Pitch section regeneration:** new content for one existing section.

The service sends the API key in the `x-goog-api-key` header and requests `application/json` output using Gemini's `responseJsonSchema`. It tries the configured model sequence—`gemini-3.6-flash`, `gemini-2.5-flash`, `gemini-2.5-flash-lite`, then `gemini-3.1-flash-lite`—and retries connection failures and HTTP 503 responses up to three times per model with increasing sleeps. It parses the returned text as JSON; empty or invalid JSON and exhaustion of all models are errors.

Controllers catch Gemini operation failures, log them, and return a workflow-specific HTTP 502 response. Successful analysis updates or creates the project's analysis record; stress tests update that record; improvements and pitch generation replace the prior generated collection after Gemini returns successfully. These calls run inline in the HTTP request.

### Project lifecycle and status

The schema defines `draft` as the default project status, while project creation explicitly sets it to `checking`. Successful operations set status to `analyzed`, `stress-tested`, `improving`, or `pitching`. Status is stored as a string rather than a database enum. The project-level `score` and `last_checked_at` fields provide a compact summary; the detailed dimension scores and narrative are in `analyses`.

### Database relationships

The domain model consists of a project, its analysis, improvement actions, and pitch sections. See [Database Design](#database-design) for fields and relationship details.

## API Documentation

All endpoints below are relative to `{API_BASE_URL}/api`. API requests and responses use JSON. Every route requires the device header; clients should also send `Accept: application/json` and, when sending a JSON body, `Content-Type: application/json`:

```http
X-Device-ID: <UUID retained by the frontend>
Accept: application/json
```

The resource endpoints use Laravel's default `data` JSON envelope. Collection endpoints return `data` as an array; individual resources return `data` as an object. Project list results are not paginated by the controller.

### Routes

| Method | Path | Purpose | Request parameters/body | Successful response |
| --- | --- | --- | --- | --- |
| `GET` | `/projects` | List projects for this device | Optional query: `search` (matches name or description), `status` (exact match) | `data: [Project]` |
| `POST` | `/projects` | Create a project | JSON fields below | `data: Project` |
| `GET` | `/projects/{project}` | Get a project and its loaded analysis, improvements, and pitch sections | `project`: project ID | `data: Project` with related data |
| `PUT`, `PATCH` | `/projects/{project}` | Update project details | Any subset of the project fields below | `data: Project` |
| `DELETE` | `/projects/{project}` | Delete a project and its cascading child rows | `project`: project ID | `{"message":"Project deleted successfully"}` |
| `POST` | `/projects/{project}/analysis` | Generate or replace the project's analysis | `project`: project ID; no body fields | `data: Analysis` |
| `POST` | `/projects/{project}/stress-test` | Generate stress-test findings on the existing analysis | `project`: project ID; no body fields | `data: Analysis` |
| `POST` | `/projects/{project}/improvement` | Generate a fresh set of improvement actions | `project`: project ID; no body fields | `data: [Improvement]` |
| `PATCH` | `/projects/{project}/improvement/{improvement}/status` | Toggle one action between `pending` and `applied` | Project and improvement IDs; no body fields | `data: Improvement` |
| `GET` | `/projects/{project}/pitch` | List saved pitch sections | `project`: project ID | `data: [PitchSection]` |
| `POST` | `/projects/{project}/pitch` | Generate and replace all eight pitch sections | `project`: project ID; no body fields | `data: [PitchSection]` |
| `PATCH` | `/projects/{project}/pitch/{section}` | Edit one pitch section | `content` (required string) | `data: PitchSection` |
| `POST` | `/projects/{project}/pitch/{section}/regenerate` | Regenerate one existing section | Project and section IDs; no body fields | `data: PitchSection` |

`{project}`, `{improvement}`, and `{section}` are database IDs. All project and child lookups are constrained to the supplied device ID and project relationship; a resource outside that scope is not returned.

### Project fields and creation example

Creation requires all four fields. Update accepts any subset:

| Field | Type | Creation validation |
| --- | --- | --- |
| `name` | string | Required; maximum 255 characters |
| `description` | string | Required |
| `target_audience` | string | Required; maximum 255 characters |
| `industry` | string | Required; maximum 255 characters |

```http
POST /api/projects
Content-Type: application/json
Accept: application/json
X-Device-ID: <UUID>
```

```json
{
  "name": "Local food exchange",
  "description": "A service connecting neighborhood growers with nearby buyers.",
  "target_audience": "Urban residents",
  "industry": "Food"
}
```

Illustrative response shape:

```json
{
  "data": {
    "id": 1,
    "name": "Local food exchange",
    "description": "A service connecting neighborhood growers with nearby buyers.",
    "target_audience": "Urban residents",
    "industry": "Food",
    "status": "checking",
    "score": null,
    "last_checked_at": null
  }
}
```

The project response includes `analysis`, `improvements`, and `pitch_sections` when the controller has loaded those relationships, such as on `GET /projects/{project}`. They are omitted from project list and create/update responses.

### AI analysis example

```http
POST /api/projects/1/analysis
Accept: application/json
X-Device-ID: <UUID>
```

The endpoint takes no body. Illustrative response shape:

```json
{
  "data": {
    "id": 1,
    "project_id": 1,
    "score": {
      "problem": 72,
      "target": 68,
      "value": 75,
      "feasibility": 61,
      "differentiation": 54,
      "overall": 66
    },
    "summary": "<Gemini-generated summary>",
    "strengths": ["<strength>"],
    "weaknesses": ["<weakness>"],
    "risks": [
      {
        "level": "medium",
        "description": "<risk description>"
      }
    ],
    "stress_test": {
      "primary_concern": null,
      "critical_questions": null,
      "assumptions": null,
      "risk_level": null
    }
  }
}
```

The `stress_test` fields are populated after the stress-test endpoint is used. The API trusts the structured Gemini response after JSON parsing; the generated values are not separately validated by a Laravel request validator.

### Filtering, editing, and status examples

```http
GET /api/projects?search=food&status=analyzed
```

```http
PATCH /api/projects/1/pitch/2
Content-Type: application/json
X-Device-ID: <UUID>

{"content":"<edited section text>"}
```

`PATCH /api/projects/1/improvement/3/status` takes no body and toggles the current value: `pending` becomes `applied`, and any other current value becomes `pending`.


## Project Structure

| Path | Responsibility |
| --- | --- |
| `routes/api.php` | API endpoint definitions and shared device middleware |
| `bootstrap/app.php` | Route registration, middleware alias, JSON exception behavior |
| `app/Http/Middleware/IdentifyDevice.php` | Requires and validates the device UUID header |
| `app/Http/Controllers/` | Project, analysis, stress-test, improvement, and pitch request handling |
| `app/Http/Requests/` | Project create/update validation |
| `app/Http/Resources/` | JSON response shapes for projects and related records |
| `app/Models/` | Eloquent models and relationships |
| `app/Services/GeminiService.php` | Gemini prompts, schemas, retries, and JSON parsing |
| `config/services.php` | Gemini API key configuration |
| `config/cors.php` | CORS policy for API paths |
| `database/migrations/` | Domain schema history |
| `database/factories/`, `database/seeders/` | Model factories and seed data |
| `tests/` | Pest/PHPUnit tests |
| `Dockerfile`, `Caddyfile` | FrankenPHP container and Caddy web-server configuration |
| `conf/nginx/nginx-site.conf` | Nginx/PHP-FPM site configuration |
| `.github/workflows/tests.yml` | GitHub Actions test workflow |

## Setup & Installation

### Requirements

- PHP 8.3 or newer, with the PDO driver for your selected database (SQLite for the default local configuration).
- Composer 2.
- A Google Gemini API key for AI-backed endpoints.
- Node.js and npm only if you use the repository's `composer setup` script or rebuild its Vite assets.

### Local setup with SQLite

1. Install PHP dependencies:

   ```sh
   composer install
   ```

2. Copy `.env.example` to `.env`. If `database/database.sqlite` does not exist, create an empty file at that path. The configured SQLite connection uses this path by default.

3. Generate an application key:

   ```sh
   php artisan key:generate
   ```

4. Add `GEMINI_API_KEY` to `.env`; it is read by `config/services.php` but is not listed in the committed `.env.example`. Do not commit the value.

5. Run the migrations:

   ```sh
   php artisan migrate
   ```

6. Start the local API:

   ```sh
   php artisan serve
   ```

By default, Laravel serves the app at `http://127.0.0.1:8000`; use that as the local API base URL, with `/api` as the API prefix.

The Composer `setup` script automates dependency installation, environment-file creation, key generation, migrations, and frontend asset installation/building. It requires Node.js/npm for its asset steps. For a minimal API-only setup, the manual steps above do not require building frontend assets.


### Useful commands

```sh
php artisan route:list --path=api
php artisan migrate:status
php artisan test
```

The GitHub Actions workflow runs `composer setup` and then `composer ci:check` on pushes to `main` and pull requests. The checked-in tests currently include only a basic example unit test; there is no comprehensive API/Gemini behavior suite yet.

## How It Works

1. **Frontend request:** The frontend sends JSON as needed and includes its retained UUID in `X-Device-ID`.
2. **Request identification:** `IdentifyDevice` checks that the header exists and is a UUID. It returns HTTP 400 before controller execution if it is missing or malformed.
3. **Scoped lookup:** The controller finds the requested project using both its ID and the device ID. Child records are accessed through that project.
4. **Validation and business operation:** Form Requests validate project create/update input; pitch content is validated inline. AI operations call the corresponding public method on `GeminiService`.
5. **Provider call:** The service sends a prompt and JSON response schema to Gemini. It retries selected transient failures and falls through its model sequence if a model fails.
6. **Persistence:** On success, the controller creates or updates the relevant analysis, improvement, or pitch-section records and updates project status/summary fields.
7. **Response:** A Laravel JSON resource serializes the persisted model into the API's `data` response envelope. Provider failures are logged and mapped to a workflow-specific 502 response.

## Deployment

The repository includes a Docker deployment path: `Dockerfile` builds on FrankenPHP with PHP 8.4, installs `pdo_mysql`, `intl`, and `zip`, installs Composer production dependencies, and starts FrankenPHP using the checked-in `Caddyfile`. Caddy serves `public/` and honors the `PORT` environment variable, defaulting to port 80. The container sets production mode, disables debug output, logs to stderr, and uses array cache/session drivers with a synchronous queue.

The image does not provide a Gemini key or database credentials; inject `GEMINI_API_KEY` and any required `DB_*` configuration through the runtime environment. The repository also contains an Nginx/PHP-FPM configuration, but no deployment provider, deployed backend URL, or automated deployment workflow is identified in the tracked configuration. The GitHub Actions workflow is for CI checks, not deployment.

## Future Improvements

These are potential follow-ups, not current capabilities:

- Add real user authentication or a safe device recovery/transfer flow; device UUID possession is currently the only project-scoping mechanism.
- Add focused API tests for device scoping, validation, relationship persistence, and Gemini failure/success handling with HTTP fakes.
- Move long-running Gemini generation to queued jobs if latency or request timeouts become a problem; define user-visible progress and retry semantics.
- Validate Gemini output against application-level rules before saving it, and version generated evaluations so a failed or repeated run cannot obscure useful prior results.
- Enforce domain constraints in the database where appropriate, including one analysis per project and controlled status/score values.
- Add provider request timeouts, rate limits, and usage/cost observability, then tune fallback and retry behavior using production measurements.
- Document the frontend repository URL and deployment environment once those URLs and ownership are confirmed.

# CLAUDE.md - Legacy E-commerce App Fix

## Project
- **Name**: ShopLegacy
- **Description**: An existing Django e-commerce application that needs bug fixes and feature completion.

## Commands
- **Install Dependencies**: `pip install -r requirements.txt`
- **Run Development Server**: `python manage.py runserver`
- **Run Tests**: `pytest`
- **Run Linter**: `ruff check .`
- **Run Type Checking**: `mypy .`
- **Run Database Migrations**: `python manage.py migrate`

## Code Style
- **Framework**: Django 4.2
- **Language**: Python 3.11
- **Styling**: Bootstrap 5, custom CSS in `static/css/`
- **File Naming**: `snake_case.py`

## Architecture & Patterns
- **Directory Structure**:
  - `/shop`: Main Django app (models, views, urls)
  - `/accounts`: User authentication app
  - `/templates`: Django templates
  - `/static`: CSS, JS, images
  - `/api`: Django Rest Framework API

- **Data Access**: Standard Django ORM. All queries are in `views.py`.
- **Authentication**: Django's built-in session authentication. Use `@login_required` decorator.
- **API**: A small REST API using Django Rest Framework in the `api/` app.

## Production-Ready Mandates
- **Security**: All form data validated with Django Forms. Use the ORM, no raw SQL.
- **Error Handling**: Custom 404/500 pages. Use the `logging` module for errors.

## Verification Workflow
1. `ruff check .` and `mypy .` must pass.
2. `pytest` must pass.
3. For UI changes, use the `dev-browser` skill to verify.

## Critical Reminders (GOTCHAS)
- **Custom User Model**: The project uses `accounts.User`, NOT `auth.User`.
- **Payment Bug**: The `process_payment` function in `shop/payments.py` has a known race condition (see `FIXME` comment). Be aware of this.
- **Do Not Modify**: `/utils/legacy_importer.py` is for a one-time data import. Do not change it.
- **Session Cache**: Updating the User model requires clearing the session cache manually in tests.

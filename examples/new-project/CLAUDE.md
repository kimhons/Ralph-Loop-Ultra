# CLAUDE.md - Task Manager App

## Project
- **Name**: TaskFlow
- **Description**: A modern task management application built with Next.js and Prisma.

## Commands
- **Install Dependencies**: `pnpm install`
- **Run Development Server**: `pnpm dev`
- **Run Tests**: `pnpm test`
- **Run Linter**: `pnpm lint`
- **Run Type Checking**: `pnpm typecheck`
- **Run Database Migrations**: `pnpm db:push`

## Code Style
- **Framework**: Next.js 14 (App Router)
- **Language**: TypeScript 5.3 (strict mode)
- **Styling**: Tailwind CSS with shadcn/ui components
- **State Management**: Zustand for client state, React Query for server state
- **Module Format**: ES Modules
- **File Naming**: `kebab-case.ts` for utilities, `PascalCase.tsx` for components

## Architecture & Patterns
- **Directory Structure**:
  - `/app`: App Router pages and layouts
  - `/components/ui`: shadcn/ui components
  - `/components/features`: Feature-specific composite components
  - `/lib`: Utilities, hooks, and configuration
  - `/prisma`: Database schema
  - `/app/api`: API routes

- **Data Fetching**: Use React Query (`@tanstack/react-query`) for all data fetching. Server components should fetch data directly.
- **API Design**: All API routes use Zod for request validation and return `{ success: boolean, data?: T, error?: { message: string } }`.
- **Component Design**: Separate container (data-aware) from presentational (data-agnostic) components.

## Production-Ready Mandates
- **Security**: All API inputs validated with Zod. Environment variables for all secrets.
- **Error Handling**: Use `react-error-boundary` for client errors. API routes return structured errors.
- **Performance**: Use `next/image` for images. Use `next/dynamic` for code splitting.

## Verification Workflow
1. `pnpm lint` and `pnpm typecheck` must pass with zero errors.
2. `pnpm test` must pass with 100% success.
3. For UI changes, use the `dev-browser` skill to visually confirm changes.

## Critical Reminders
- The database is SQLite for development, PostgreSQL for production.
- All date/time values are stored in UTC.

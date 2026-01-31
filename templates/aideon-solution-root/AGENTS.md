# Aideon Platform - Service Catalog for AI Agents

This document provides a comprehensive catalog of all 45+ microservices in the Aideon platform. It is intended to be used by AI agents to understand the purpose, technology, and dependencies of each service.

---

## Core Services

### auth-service (`repos/core/auth-service/`)
- **Purpose**: Authentication and authorization
- **Tech Stack**: Node.js, TypeScript, PostgreSQL
- **API Base**: `/api/v1/auth`
- **Key Endpoints**: `/login`, `/logout`, `/refresh`, `/verify`
- **Dependencies**: user-service, session-service
- **CLAUDE.md**: `repos/core/auth-service/CLAUDE.md`

### user-service (`repos/core/user-service/`)
- **Purpose**: User profile and preferences management
- **Tech Stack**: Node.js, TypeScript, PostgreSQL
- **API Base**: `/api/v1/users`
- **Key Endpoints**: `/profile`, `/preferences`, `/settings`
- **Dependencies**: auth-service
- **CLAUDE.md**: `repos/core/user-service/CLAUDE.md`

[... continue for all 45+ services ...]

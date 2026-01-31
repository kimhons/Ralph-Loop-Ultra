#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Ralph Ultra Skill: Frontend Guardian
# ==============================================================================
# UI/UX design quality guardian — accessibility, responsive design, design system health.
#
# Contract:
#   skill_name()         - Returns skill name
#   skill_version()      - Returns semver version
#   skill_run()          - Main execution (args: project_dir, config_json_path)
#   skill_check_deps()   - Verifies dependencies
# ==============================================================================

skill_name() {
  echo "frontend-guardian"
}

skill_version() {
  echo "1.0.0"
}

skill_check_deps() {
  local missing=()

  if ! command -v jq &>/dev/null; then
    missing+=("jq")
  fi

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Missing required dependencies: ${missing[*]}"
    return 1
  fi

  # Optional dependencies (warnings only)
  if ! command -v npx &>/dev/null; then
    ru_log_warn "npx not found - Lighthouse integration disabled"
  fi

  return 0
}

# ==============================================================================
# Helper Functions
# ==============================================================================

detect_frontend_framework() {
  local project_dir="$1"
  local framework="unknown"

  # Next.js detection
  if [[ -f "${project_dir}/next.config.js" ]] || \
     [[ -f "${project_dir}/next.config.mjs" ]] || \
     [[ -f "${project_dir}/next.config.ts" ]] || \
     [[ -d "${project_dir}/app" ]] || \
     [[ -d "${project_dir}/pages" ]]; then
    framework="Next.js"
  # React detection
  elif [[ -f "${project_dir}/package.json" ]] && grep -q '"react"' "${project_dir}/package.json" 2>/dev/null; then
    framework="React"
  # Vue detection
  elif [[ -f "${project_dir}/vue.config.js" ]] || \
       find "${project_dir}/src" -name "*.vue" 2>/dev/null | grep -q .; then
    framework="Vue"
  # Svelte detection
  elif [[ -f "${project_dir}/svelte.config.js" ]] || \
       [[ -d "${project_dir}/src/routes" ]] && [[ -f "${project_dir}/package.json" ]] && grep -q '"svelte"' "${project_dir}/package.json" 2>/dev/null; then
    framework="Svelte"
  # Angular detection
  elif [[ -f "${project_dir}/angular.json" ]]; then
    framework="Angular"
  # Flutter Web detection
  elif [[ -d "${project_dir}/web" ]] && [[ -f "${project_dir}/pubspec.yaml" ]]; then
    framework="Flutter Web"
  # Static HTML
  elif find "${project_dir}" -maxdepth 2 -name "*.html" 2>/dev/null | grep -q .; then
    framework="Static HTML"
  fi

  echo "$framework"
}

analyze_accessibility() {
  local project_dir="$1"
  local violations=()
  local score=100
  local wcag_a=0 wcag_aa=0 wcag_aaa=0

  ru_log_info "Analyzing accessibility..."

  # Find all relevant files
  local files=()
  while IFS= read -r file; do
    files+=("$file")
  done < <(find "$project_dir" \( -name "*.jsx" -o -name "*.tsx" -o -name "*.html" -o -name "*.vue" \) 2>/dev/null | head -100)

  local total_files=${#files[@]}
  [[ $total_files -eq 0 ]] && total_files=1

  local img_no_alt=0 heading_issues=0 form_issues=0 lang_missing=0

  for file in "${files[@]}"; do
    # Check for images without alt attributes
    local img_count=$(grep -o '<img[^>]*>' "$file" 2>/dev/null | grep -cv 'alt=' || true)
    img_no_alt=$((img_no_alt + img_count))

    # Check heading hierarchy
    if grep -qE '<h[1-6]' "$file" 2>/dev/null; then
      local first_heading=$(grep -oE '<h[1-6]' "$file" 2>/dev/null | head -1 | grep -o '[1-6]' || echo "1")
      if [[ "$first_heading" != "1" ]]; then
        ((heading_issues++)) || true
      fi
    fi

    # Check for form inputs without labels
    local input_count=$(grep -o '<input[^>]*>' "$file" 2>/dev/null | wc -l | tr -d ' ')
    local label_count=$(grep -cE '(<label|aria-label=|aria-labelledby=)' "$file" 2>/dev/null || echo "0")
    if [[ $input_count -gt $label_count ]]; then
      ((form_issues++)) || true
    fi

    # Check for lang attribute on HTML tag
    if [[ "$file" == *.html ]] && ! grep -q '<html[^>]*lang=' "$file" 2>/dev/null; then
      ((lang_missing++)) || true
    fi
  done

  # Calculate violations
  if [[ $img_no_alt -gt 0 ]]; then
    violations+=("{\"type\":\"missing_alt_text\",\"count\":$img_no_alt,\"wcag_level\":\"A\"}")
    score=$((score - 15))
    ((wcag_a++)) || true
  fi

  if [[ $heading_issues -gt 0 ]]; then
    violations+=("{\"type\":\"heading_hierarchy\",\"count\":$heading_issues,\"wcag_level\":\"AA\"}")
    score=$((score - 10))
    ((wcag_aa++)) || true
  fi

  if [[ $form_issues -gt 0 ]]; then
    violations+=("{\"type\":\"form_labels_missing\",\"count\":$form_issues,\"wcag_level\":\"A\"}")
    score=$((score - 20))
    ((wcag_a++)) || true
  fi

  if [[ $lang_missing -gt 0 ]]; then
    violations+=("{\"type\":\"missing_lang_attribute\",\"count\":$lang_missing,\"wcag_level\":\"A\"}")
    score=$((score - 5))
    ((wcag_a++)) || true
  fi

  [[ $score -lt 0 ]] && score=0

  # Build violations array
  local violations_json="[]"
  if [[ ${#violations[@]} -gt 0 ]]; then
    violations_json="[$(IFS=,; echo "${violations[*]}")]"
  fi

  jq -n \
    --argjson score "$score" \
    --argjson violations "$violations_json" \
    --argjson wcag_a "$wcag_a" \
    --argjson wcag_aa "$wcag_aa" \
    --argjson wcag_aaa "$wcag_aaa" \
    '{
      score: $score,
      violations: $violations,
      wcag_compliance: {
        level_a_violations: $wcag_a,
        level_aa_violations: $wcag_aa,
        level_aaa_violations: $wcag_aaa
      }
    }'
}

analyze_responsive_design() {
  local project_dir="$1"

  ru_log_info "Analyzing responsive design..."

  local breakpoint_count=0
  local has_viewport=false
  local mobile_ready=true
  local issues=()

  # Find CSS/SCSS files
  local css_files=()
  while IFS= read -r file; do
    css_files+=("$file")
  done < <(find "$project_dir" \( -name "*.css" -o -name "*.scss" -o -name "*.sass" \) 2>/dev/null | head -50)

  # Count media queries
  for file in "${css_files[@]}"; do
    local mq_count=$(grep -c '@media' "$file" 2>/dev/null || echo "0")
    breakpoint_count=$((breakpoint_count + mq_count))

    # Check for fixed pixel widths
    if grep -qE 'width:\s*[0-9]{4,}px' "$file" 2>/dev/null; then
      issues+=("{\"type\":\"fixed_large_width\",\"file\":\"$(basename "$file")\"}")
      mobile_ready=false
    fi
  done

  # Check for viewport meta tag
  while IFS= read -r file; do
    if grep -q '<meta name="viewport"' "$file" 2>/dev/null; then
      has_viewport=true
      break
    fi
  done < <(find "$project_dir" -name "*.html" 2>/dev/null | head -20)

  if [[ "$has_viewport" == "false" ]]; then
    issues+=("{\"type\":\"missing_viewport_meta\"}")
    mobile_ready=false
  fi

  # Build issues array
  local issues_json="[]"
  if [[ ${#issues[@]} -gt 0 ]]; then
    issues_json="[$(IFS=,; echo "${issues[*]}")]"
  fi

  jq -n \
    --argjson breakpoints "$breakpoint_count" \
    --argjson issues "$issues_json" \
    --argjson mobile_ready "$([ "$mobile_ready" = true ] && echo true || echo false)" \
    '{
      breakpoints: $breakpoints,
      issues: $issues,
      mobile_ready: $mobile_ready
    }'
}

analyze_design_system() {
  local project_dir="$1"

  ru_log_info "Analyzing design system..."

  local type="none"
  local color_count=0
  local font_count=0
  local spacing_count=0
  local storybook_configured=false

  # Detect Tailwind
  if [[ -f "${project_dir}/tailwind.config.js" ]] || \
     [[ -f "${project_dir}/tailwind.config.ts" ]]; then
    type="Tailwind CSS"
  fi

  # Detect CSS Modules
  if find "$project_dir" -name "*.module.css" 2>/dev/null | grep -q .; then
    [[ "$type" == "none" ]] && type="CSS Modules" || type="${type}, CSS Modules"
  fi

  # Detect Styled Components
  if [[ -f "${project_dir}/package.json" ]] && grep -q 'styled-components' "${project_dir}/package.json" 2>/dev/null; then
    [[ "$type" == "none" ]] && type="Styled Components" || type="${type}, Styled Components"
  fi

  # Count unique colors in CSS
  local css_files=()
  while IFS= read -r file; do
    css_files+=("$file")
  done < <(find "$project_dir" \( -name "*.css" -o -name "*.scss" \) 2>/dev/null | head -30)

  local unique_colors=()
  for file in "${css_files[@]}"; do
    while IFS= read -r color; do
      unique_colors+=("$color")
    done < <(grep -oE '#[0-9a-fA-F]{3,6}|rgb\([^)]+\)|rgba\([^)]+\)' "$file" 2>/dev/null | sort -u)
  done
  color_count=$(printf '%s\n' "${unique_colors[@]}" 2>/dev/null | sort -u | wc -l | tr -d ' ')

  # Count font sizes
  local unique_fonts=()
  for file in "${css_files[@]}"; do
    while IFS= read -r size; do
      unique_fonts+=("$size")
    done < <(grep -oE 'font-size:\s*[0-9.]+(px|rem|em)' "$file" 2>/dev/null | sort -u)
  done
  font_count=$(printf '%s\n' "${unique_fonts[@]}" 2>/dev/null | sort -u | wc -l | tr -d ' ')

  # Check for Storybook
  if [[ -d "${project_dir}/.storybook" ]] || [[ -d "${project_dir}/storybook" ]]; then
    storybook_configured=true
  fi

  jq -n \
    --arg type "$type" \
    --argjson color_count "$color_count" \
    --argjson font_count "$font_count" \
    --argjson spacing_count "$spacing_count" \
    --argjson storybook "$storybook_configured" \
    '{
      type: $type,
      color_count: $color_count,
      font_count: $font_count,
      spacing_count: $spacing_count,
      token_consistency: {
        colors_diverse: ($color_count > 30),
        fonts_diverse: ($font_count > 10)
      }
    }'
}

analyze_performance() {
  local project_dir="$1"

  ru_log_info "Analyzing performance..."

  local lazy_loading=false
  local code_splitting=false
  local font_strategy="none"
  local css_size=0

  # Check for lazy loading
  while IFS= read -r file; do
    if grep -qE '(loading="lazy"|React\.lazy|next/dynamic)' "$file" 2>/dev/null; then
      lazy_loading=true
      break
    fi
  done < <(find "$project_dir" \( -name "*.jsx" -o -name "*.tsx" -o -name "*.js" -o -name "*.ts" \) 2>/dev/null | head -50)

  # Check for dynamic imports (code splitting)
  while IFS= read -r file; do
    if grep -qE 'import\(' "$file" 2>/dev/null; then
      code_splitting=true
      break
    fi
  done < <(find "$project_dir" \( -name "*.js" -o -name "*.ts" -o -name "*.jsx" -o -name "*.tsx" \) 2>/dev/null | head -50)

  # Check font loading strategy
  while IFS= read -r file; do
    if grep -qE 'font-display:\s*(swap|optional|fallback)' "$file" 2>/dev/null; then
      font_strategy="optimized"
      break
    elif grep -qE '<link[^>]*rel="preload"[^>]*as="font"' "$file" 2>/dev/null; then
      font_strategy="preload"
      break
    fi
  done < <(find "$project_dir" \( -name "*.css" -o -name "*.html" \) 2>/dev/null | head -30)

  # Calculate total CSS size
  while IFS= read -r file; do
    local size=$(ru_platform_file_size "$file" 2>/dev/null || echo "0")
    css_size=$((css_size + size))
  done < <(find "$project_dir" -name "*.css" 2>/dev/null | head -50)

  jq -n \
    --argjson lazy_loading "$([ "$lazy_loading" = true ] && echo true || echo false)" \
    --argjson code_splitting "$([ "$code_splitting" = true ] && echo true || echo false)" \
    --arg font_strategy "$font_strategy" \
    --argjson css_size "$css_size" \
    '{
      lazy_loading: $lazy_loading,
      code_splitting: $code_splitting,
      font_strategy: $font_strategy,
      css_size_bytes: $css_size
    }'
}

analyze_components() {
  local project_dir="$1"

  ru_log_info "Analyzing components..."

  local component_count=0
  local tested_count=0
  local has_types=false

  # Find component files
  local component_files=()
  while IFS= read -r file; do
    component_files+=("$file")
  done < <(find "$project_dir" \( -name "*.jsx" -o -name "*.tsx" -o -name "*.vue" \) 2>/dev/null | grep -i component | head -100)

  component_count=${#component_files[@]}

  # Check for TypeScript (type coverage)
  if find "$project_dir" -name "*.tsx" 2>/dev/null | grep -q .; then
    has_types=true
  fi

  # Count components with tests
  for comp_file in "${component_files[@]}"; do
    local basename=$(basename "$comp_file" | sed 's/\.(jsx|tsx|vue)$//')
    local dirname=$(dirname "$comp_file")

    # Check for test files
    if [[ -f "${dirname}/${basename}.test.tsx" ]] || \
       [[ -f "${dirname}/${basename}.test.jsx" ]] || \
       [[ -f "${dirname}/${basename}.spec.tsx" ]] || \
       [[ -f "${dirname}/__tests__/${basename}.test.tsx" ]]; then
      ((tested_count++)) || true
    fi
  done

  jq -n \
    --argjson count "$component_count" \
    --argjson tested "$tested_count" \
    --argjson has_types "$([ "$has_types" = true ] && echo true || echo false)" \
    '{
      count: $count,
      tested_count: $tested,
      type_coverage: $has_types
    }'
}

# ==============================================================================
# Main Execution
# ==============================================================================

skill_run() {
  local project_dir="${1:-}"
  local config_json_path="${2:-}"

  if [[ -z "$project_dir" ]] || [[ ! -d "$project_dir" ]]; then
    ru_log_error "Invalid project directory: $project_dir"
    jq -n '{error: "Invalid project directory"}'
    return 1
  fi

  ru_log_info "Running frontend-guardian on $project_dir"

  # Detect framework
  local framework
  framework=$(detect_frontend_framework "$project_dir")

  # Run analyses
  local accessibility_json
  accessibility_json=$(analyze_accessibility "$project_dir")

  local responsive_json
  responsive_json=$(analyze_responsive_design "$project_dir")

  local design_system_json
  design_system_json=$(analyze_design_system "$project_dir")

  local performance_json
  performance_json=$(analyze_performance "$project_dir")

  local components_json
  components_json=$(analyze_components "$project_dir")

  # Check for Storybook
  local storybook_configured=false
  if [[ -d "${project_dir}/.storybook" ]]; then
    storybook_configured=true
  fi

  # Generate recommendations
  local recommendations=()

  local a11y_score
  a11y_score=$(echo "$accessibility_json" | jq -r '.score')
  if [[ $a11y_score -lt 80 ]]; then
    recommendations+=("\"Improve accessibility: Score is ${a11y_score}/100. Fix WCAG violations.\"")
  fi

  local mobile_ready
  mobile_ready=$(echo "$responsive_json" | jq -r '.mobile_ready')
  if [[ "$mobile_ready" == "false" ]]; then
    recommendations+=("\"Add responsive design: Include viewport meta tag and media queries.\"")
  fi

  local color_count
  color_count=$(echo "$design_system_json" | jq -r '.color_count')
  if [[ $color_count -gt 30 ]]; then
    recommendations+=("\"Consolidate design tokens: ${color_count} unique colors detected. Use CSS variables or Tailwind theme.\"")
  fi

  if [[ "$storybook_configured" == "false" ]] && [[ "$framework" != "unknown" ]]; then
    recommendations+=("\"Add Storybook for component documentation and testing.\"")
  fi

  local lazy_loading
  lazy_loading=$(echo "$performance_json" | jq -r '.lazy_loading')
  if [[ "$lazy_loading" == "false" ]]; then
    recommendations+=("\"Implement lazy loading for images and components to improve performance.\"")
  fi

  # Build recommendations array
  local recommendations_json="[]"
  if [[ ${#recommendations[@]} -gt 0 ]]; then
    recommendations_json="[$(IFS=,; echo "${recommendations[*]}")]"
  fi

  # Output final JSON
  jq -n \
    --arg framework "$framework" \
    --argjson accessibility "$accessibility_json" \
    --argjson responsive "$responsive_json" \
    --argjson design_system "$design_system_json" \
    --argjson performance "$performance_json" \
    --argjson components "$components_json" \
    --argjson storybook "$storybook_configured" \
    --argjson recommendations "$recommendations_json" \
    '{
      framework: $framework,
      accessibility: $accessibility,
      responsive: $responsive,
      design_system: $design_system,
      performance: $performance,
      components: $components,
      storybook_configured: $storybook,
      recommendations: $recommendations
    }'

  return 0
}

# Execute if run directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  skill_check_deps || exit 1
  skill_run "$@"
fi

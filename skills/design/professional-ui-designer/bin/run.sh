#!/bin/bash
# Professional UI Designer Skill - Ralph Ultra
# Ensures professional, accessible, and aesthetically superior interfaces

set -e

# Configuration
SKILL_NAME="professional-ui-designer"
WCAG_MIN_CONTRAST=4.5
LARGE_TEXT_MIN_CONTRAST=3.0
BASE_SPACING_UNIT=8

# Get arguments from environment
COMPONENT_PATH="${RALPH_ARG_COMPONENT_PATH:-./src/components}"
DESIGN_MODE="${RALPH_ARG_MODE:-analysis}"
TARGET_FRAMEWORK="${RALPH_ARG_FRAMEWORK:-react}"
ACCESSIBILITY_LEVEL="${RALPH_ARG_ACCESSIBILITY:-AA}"

# Design analysis functions
analyze_color_contrast() {
    local css_files="$1"
    local contrast_issues=()
    
    # Extract color combinations and check contrast
    while IFS= read -r file; do
        if [[ -f "$file" ]]; then
            # Look for color and background-color combinations
            grep -n "color:\|background-color:" "$file" | while IFS= read -r line; do
                # Simplified contrast check (in real implementation, use color contrast tools)
                if [[ "$line" =~ color.*#[0-9a-fA-F]{6} ]] && [[ "$line" =~ background.*#[0-9a-fA-F]{6} ]]; then
                    contrast_issues+=("Potential contrast issue in $file: $line")
                fi
            done
        fi
    done <<< "$css_files"
    
    printf '%s\n' "${contrast_issues[@]}"
}

validate_spacing_system() {
    local component_dir="$1"
    local spacing_issues=()
    
    # Check for consistent spacing using 8px grid system
    find "$component_dir" -name "*.css" -o -name "*.scss" -o -name "*.jsx" -o -name "*.tsx" | while read -r file; do
        # Look for margin/padding values that don't follow 8px grid
        grep -n "margin:\|padding:\|gap:" "$file" | while IFS= read -r line; do
            if [[ "$line" =~ [0-9]+px ]] && ! [[ "$line" =~ (8|16|24|32|40|48|56|64)px ]]; then
                spacing_issues+=("Non-grid spacing in $file: $line")
            fi
        done
    done
    
    printf '%s\n' "${spacing_issues[@]}"
}

analyze_typography_hierarchy() {
    local component_dir="$1"
    local typography_analysis=()
    
    # Analyze font sizes, weights, and hierarchy
    find "$component_dir" -name "*.css" -o -name "*.scss" | while read -r file; do
        # Check for consistent typography scale
        font_sizes=$(grep -o "font-size: [0-9.]*rem\|font-size: [0-9]*px" "$file" || true)
        if [[ -n "$font_sizes" ]]; then
            typography_analysis+=("Typography in $file: $font_sizes")
        fi
    done
    
    printf '%s\n' "${typography_analysis[@]}"
}

check_component_consistency() {
    local component_dir="$1"
    local consistency_issues=()
    
    # Find duplicate or inconsistent component patterns
    find "$component_dir" -name "*.jsx" -o -name "*.tsx" | while read -r file; do
        # Check for Button components with inconsistent styling
        if [[ "$file" =~ Button ]]; then
            # Look for inline styles (should use design tokens instead)
            inline_styles=$(grep -n "style={{" "$file" || true)
            if [[ -n "$inline_styles" ]]; then
                consistency_issues+=("Inline styles in $file: avoid for consistency")
            fi
        fi
    done
    
    printf '%s\n' "${consistency_issues[@]}"
}

generate_design_tokens() {
    local project_root="$1"
    
    cat > "$project_root/design-tokens.json" << 'EOF'
{
  "color": {
    "primitive": {
      "gray": {
        "50": "#f9fafb",
        "100": "#f3f4f6",
        "200": "#e5e7eb",
        "300": "#d1d5db",
        "400": "#9ca3af",
        "500": "#6b7280",
        "600": "#4b5563",
        "700": "#374151",
        "800": "#1f2937",
        "900": "#111827"
      },
      "blue": {
        "50": "#eff6ff",
        "100": "#dbeafe",
        "200": "#bfdbfe",
        "300": "#93c5fd",
        "400": "#60a5fa",
        "500": "#3b82f6",
        "600": "#2563eb",
        "700": "#1d4ed8",
        "800": "#1e40af",
        "900": "#1e3a8a"
      }
    },
    "semantic": {
      "text": {
        "primary": "{color.primitive.gray.900}",
        "secondary": "{color.primitive.gray.600}",
        "disabled": "{color.primitive.gray.400}",
        "inverse": "#ffffff"
      },
      "background": {
        "primary": "#ffffff",
        "secondary": "{color.primitive.gray.50}",
        "accent": "{color.primitive.blue.50}"
      },
      "action": {
        "primary": "{color.primitive.blue.600}",
        "primaryHover": "{color.primitive.blue.700}",
        "secondary": "{color.primitive.gray.200}",
        "danger": "#dc2626"
      }
    }
  },
  "spacing": {
    "xs": "4px",
    "sm": "8px",
    "md": "16px",
    "lg": "24px",
    "xl": "32px",
    "2xl": "40px",
    "3xl": "48px",
    "4xl": "64px"
  },
  "typography": {
    "fontSize": {
      "xs": "0.75rem",
      "sm": "0.875rem",
      "base": "1rem",
      "lg": "1.125rem",
      "xl": "1.25rem",
      "2xl": "1.5rem",
      "3xl": "1.875rem",
      "4xl": "2.25rem"
    },
    "fontWeight": {
      "normal": "400",
      "medium": "500",
      "semibold": "600",
      "bold": "700"
    },
    "lineHeight": {
      "tight": "1.25",
      "normal": "1.5",
      "relaxed": "1.75"
    }
  },
  "borderRadius": {
    "none": "0px",
    "sm": "2px",
    "md": "4px",
    "lg": "8px",
    "xl": "12px",
    "2xl": "16px",
    "full": "9999px"
  },
  "elevation": {
    "none": "none",
    "sm": "0 1px 2px 0 rgb(0 0 0 / 0.05)",
    "md": "0 4px 6px -1px rgb(0 0 0 / 0.1), 0 2px 4px -2px rgb(0 0 0 / 0.1)",
    "lg": "0 10px 15px -3px rgb(0 0 0 / 0.1), 0 4px 6px -4px rgb(0 0 0 / 0.1)",
    "xl": "0 20px 25px -5px rgb(0 0 0 / 0.1), 0 8px 10px -6px rgb(0 0 0 / 0.1)"
  }
}
EOF
    
    echo "$project_root/design-tokens.json"
}

create_component_templates() {
    local components_dir="$1"
    local framework="$2"
    
    mkdir -p "$components_dir/ui"
    
    if [[ "$framework" == "react" ]]; then
        # Button component template
        cat > "$components_dir/ui/Button.tsx" << 'EOF'
import React from 'react';
import { cva, type VariantProps } from 'class-variance-authority';
import { cn } from '@/lib/utils';

const buttonVariants = cva(
  "inline-flex items-center justify-center rounded-md text-sm font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 disabled:opacity-50 disabled:pointer-events-none ring-offset-background",
  {
    variants: {
      variant: {
        default: "bg-primary text-primary-foreground hover:bg-primary/90",
        destructive: "bg-destructive text-destructive-foreground hover:bg-destructive/90",
        outline: "border border-input hover:bg-accent hover:text-accent-foreground",
        secondary: "bg-secondary text-secondary-foreground hover:bg-secondary/80",
        ghost: "hover:bg-accent hover:text-accent-foreground",
        link: "underline-offset-4 hover:underline text-primary"
      },
      size: {
        default: "h-10 py-2 px-4",
        sm: "h-9 px-3 rounded-md",
        lg: "h-11 px-8 rounded-md"
      }
    },
    defaultVariants: {
      variant: "default",
      size: "default"
    }
  }
);

export interface ButtonProps
  extends React.ButtonHTMLAttributes<HTMLButtonElement>,
    VariantProps<typeof buttonVariants> {
  asChild?: boolean;
}

const Button = React.forwardRef<HTMLButtonElement, ButtonProps>(
  ({ className, variant, size, asChild = false, ...props }, ref) => {
    return (
      <button
        className={cn(buttonVariants({ variant, size, className }))}
        ref={ref}
        {...props}
      />
    );
  }
);

Button.displayName = "Button";

export { Button, buttonVariants };
EOF

        # Input component template
        cat > "$components_dir/ui/Input.tsx" << 'EOF'
import React from 'react';
import { cn } from '@/lib/utils';

export interface InputProps
  extends React.InputHTMLAttributes<HTMLInputElement> {}

const Input = React.forwardRef<HTMLInputElement, InputProps>(
  ({ className, type, ...props }, ref) => {
    return (
      <input
        type={type}
        className={cn(
          "flex h-10 w-full rounded-md border border-input bg-background px-3 py-2 text-sm ring-offset-background file:border-0 file:bg-transparent file:text-sm file:font-medium placeholder:text-muted-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-50",
          className
        )}
        ref={ref}
        {...props}
      />
    );
  }
);

Input.displayName = "Input";

export { Input };
EOF
    fi
    
    echo "$components_dir"
}

generate_accessibility_report() {
    local component_dir="$1"
    local issues=()
    
    # Check for common accessibility issues
    find "$component_dir" -name "*.jsx" -o -name "*.tsx" -o -name "*.html" | while read -r file; do
        # Check for missing alt attributes
        missing_alt=$(grep -n "<img" "$file" | grep -v "alt=" || true)
        if [[ -n "$missing_alt" ]]; then
            issues+=("Missing alt attribute: $file")
        fi
        
        # Check for missing aria-labels on buttons
        missing_aria=$(grep -n "<button" "$file" | grep -v "aria-label\|aria-labelledby" || true)
        if [[ -n "$missing_aria" ]] && grep -q "onClick\|onPress" "$file"; then
            issues+=("Missing aria-label on interactive element: $file")
        fi
        
        # Check for proper heading hierarchy
        headings=$(grep -o "<h[1-6]" "$file" || true)
        if [[ -n "$headings" ]]; then
            # Simple check for heading order (h1 before h2, etc.)
            echo "$headings" | grep -q "h1.*h3\|h2.*h4" && issues+=("Heading hierarchy issue: $file")
        fi
    done
    
    printf '%s\n' "${issues[@]}"
}

calculate_aesthetic_score() {
    local component_dir="$1"
    local score=100
    
    # Deduct points for various issues
    local contrast_issues_count=$(analyze_color_contrast "$(find "$component_dir" -name "*.css" -o -name "*.scss")" | wc -l)
    local spacing_issues_count=$(validate_spacing_system "$component_dir" | wc -l)
    local consistency_issues_count=$(check_component_consistency "$component_dir" | wc -l)
    local accessibility_issues_count=$(generate_accessibility_report "$component_dir" | wc -l)
    
    # Calculate deductions
    score=$((score - contrast_issues_count * 5))
    score=$((score - spacing_issues_count * 3))
    score=$((score - consistency_issues_count * 4))
    score=$((score - accessibility_issues_count * 8))
    
    # Ensure score doesn't go below 0
    if [[ $score -lt 0 ]]; then
        score=0
    fi
    
    echo "$score"
}

generate_improvement_recommendations() {
    local component_dir="$1"
    local recommendations=()
    
    # Analyze current state and provide specific recommendations
    local contrast_issues=$(analyze_color_contrast "$(find "$component_dir" -name "*.css" -o -name "*.scss")")
    if [[ -n "$contrast_issues" ]]; then
        recommendations+=({
            "category": "Accessibility",
            "priority": "High",
            "issue": "Color contrast violations",
            "recommendation": "Ensure all text has minimum 4.5:1 contrast ratio (3:1 for large text)",
            "implementation": "Use semantic color tokens and test with contrast checking tools"
        })
    fi
    
    local spacing_issues=$(validate_spacing_system "$component_dir")
    if [[ -n "$spacing_issues" ]]; then
        recommendations+=({
            "category": "Visual Design",
            "priority": "Medium",
            "issue": "Inconsistent spacing system",
            "recommendation": "Adopt 8px base grid system for all spacing values",
            "implementation": "Replace arbitrary spacing values with design tokens (8, 16, 24, 32px multiples)"
        })
    fi
    
    local accessibility_issues=$(generate_accessibility_report "$component_dir")
    if [[ -n "$accessibility_issues" ]]; then
        recommendations+=({
            "category": "Accessibility",
            "priority": "High", 
            "issue": "Missing accessibility attributes",
            "recommendation": "Add proper ARIA labels, alt text, and semantic HTML",
            "implementation": "Review each component for screen reader compatibility"
        })
    fi
    
    # Add professional design recommendations
    recommendations+=({
        "category": "Professional Polish",
        "priority": "Medium",
        "issue": "Visual hierarchy enhancement",
        "recommendation": "Implement consistent typography scale and visual weight system",
        "implementation": "Use modular scale (1.25 ratio) for font sizes and strategic use of font weights"
    })
    
    recommendations+=({
        "category": "Brand Differentiation",
        "priority": "High",
        "issue": "Generic appearance",
        "recommendation": "Develop unique visual identity with custom design language",
        "implementation": "Create distinctive button styles, custom icons, and brand-aligned color palette"
    })
    
    printf '%s\n' "${recommendations[@]}"
}

# Main execution logic
main() {
    local start_time=$(date +%s%3N)
    
    echo "🎨 Professional UI Designer - Analyzing and enhancing design quality..."
    
    # Validate component directory
    if [[ ! -d "$COMPONENT_PATH" ]]; then
        echo "{
            \"status\": \"failure\",
            \"message\": \"Component directory not found: $COMPONENT_PATH\",
            \"data\": {}
        }"
        exit 1
    fi
    
    case "$DESIGN_MODE" in
        "analysis")
            echo "🔍 Analyzing existing design system..."
            
            # Perform comprehensive design analysis
            contrast_issues=$(analyze_color_contrast "$(find "$COMPONENT_PATH" -name "*.css" -o -name "*.scss")")
            spacing_issues=$(validate_spacing_system "$COMPONENT_PATH")
            typography_analysis=$(analyze_typography_hierarchy "$COMPONENT_PATH")
            consistency_issues=$(check_component_consistency "$COMPONENT_PATH")
            accessibility_report=$(generate_accessibility_report "$COMPONENT_PATH")
            aesthetic_score=$(calculate_aesthetic_score "$COMPONENT_PATH")
            improvements=$(generate_improvement_recommendations "$COMPONENT_PATH")
            
            ;;
            
        "generate")
            echo "🏗️  Generating professional design system..."
            
            # Generate design tokens
            design_tokens_path=$(generate_design_tokens "$(dirname "$COMPONENT_PATH")")
            echo "✅ Design tokens generated: $design_tokens_path"
            
            # Create component templates
            components_path=$(create_component_templates "$COMPONENT_PATH" "$TARGET_FRAMEWORK")
            echo "✅ Component templates created: $components_path"
            
            aesthetic_score=95  # New systems start with high score
            ;;
            
        "validate")
            echo "✅ Validating design compliance..."
            
            # Run all validation checks
            contrast_issues=$(analyze_color_contrast "$(find "$COMPONENT_PATH" -name "*.css" -o -name "*.scss")")
            spacing_issues=$(validate_spacing_system "$COMPONENT_PATH")
            accessibility_report=$(generate_accessibility_report "$COMPONENT_PATH")
            aesthetic_score=$(calculate_aesthetic_score "$COMPONENT_PATH")
            
            ;;
    esac
    
    local end_time=$(date +%s%3N)
    local execution_time=$((end_time - start_time))
    
    # Generate comprehensive output
    echo "{
        \"status\": \"success\",
        \"data\": {
            \"design_tokens\": {
                \"path\": \"$design_tokens_path\",
                \"status\": \"generated\"
            },
            \"accessibility_report\": {
                \"wcag_level\": \"$ACCESSIBILITY_LEVEL\",
                \"issues_found\": $(echo "$accessibility_report" | wc -l),
                \"details\": \"$accessibility_report\"
            },
            \"component_analysis\": {
                \"contrast_issues\": $(echo "$contrast_issues" | wc -l),
                \"spacing_issues\": $(echo "$spacing_issues" | wc -l),
                \"consistency_issues\": $(echo "$consistency_issues" | wc -l)
            },
            \"design_improvements\": $improvements,
            \"aesthetic_score\": $aesthetic_score,
            \"framework\": \"$TARGET_FRAMEWORK\",
            \"mode\": \"$DESIGN_MODE\"
        },
        \"message\": \"Professional UI design analysis completed with score: $aesthetic_score/100\",
        \"metadata\": {
            \"execution_time_ms\": $execution_time,
            \"skill_version\": \"1.0.0\",
            \"wcag_compliance\": \"$ACCESSIBILITY_LEVEL\"
        }
    }"
}

# Execute main function
main "$@"
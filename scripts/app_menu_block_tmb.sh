#!/usr/bin/env bash
# Give the New tab / New window / New Incognito app-menu buttons a top margin
# and rounded top corners while keeping TMB's square bottom edges.
set -euo pipefail

if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
  source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
  tma_ui_optional 'TMB APP MENU BLOCKS' "$0" "$@"
fi

src="${1:?usage: app_menu_block_tmb.sh chromium-src}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
include() {
  local file="$1" header="$2"
  grep -Fq "#include \"$header\"" "$file" && return 0
  sed "0,/#include /s@#include @#include \"$header\"\n#include @" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}

provider="$src/chrome/browser/ui/views/chrome_layout_provider.cc"
button="$src/chrome/browser/ui/views/app_menu/app_menu_block_button.cc"
[[ -f "$provider" && -f "$button" ]] || {
  printf 'error: app menu sources missing under %s\n' "$src" >&2
  exit 1
}

if ! grep -Fq 'TMB block buttons have a top margin.' "$provider"; then
  awk '
    /case INSETS_ACTION_APP_MENU_BLOCK_MARGIN:/ {
      print
      print "      // TMB block buttons have a top margin."
      next
    }
    /return gfx::Insets::TLBR\(0, 12, 8, 12\);/ {
      sub(/TLBR\(0, 12, 8, 12\)/, "TLBR(12, 12, 8, 12)")
    }
    { print }
  ' "$provider" > "$work/edit"
  copy_changed "$work/edit" "$provider"
fi

for header in cc/paint/paint_flags.h third_party/skia/include/core/SkRRect.h \
    ui/color/color_provider.h ui/color/color_variant.h ui/gfx/canvas.h \
    ui/gfx/geometry/rect_f.h ui/gfx/geometry/rounded_corners_f.h \
    ui/gfx/geometry/skia_conversions.h ui/views/view.h; do
  include "$button" "$header"
done

if ! grep -Fq 'class TmbTopRoundedBlockBorder final' "$button"; then
  cat > "$work/border" <<'CPP'
namespace {

// TMB top block buttons have rounded top corners and square bottom corners.
class TmbTopRoundedBlockBorder final : public views::Border {
 public:
  TmbTopRoundedBlockBorder(float top_radius, ui::ColorVariant color)
      : top_radius_(top_radius) {
    set_color(color);
  }
  TmbTopRoundedBlockBorder(const TmbTopRoundedBlockBorder&) = delete;
  TmbTopRoundedBlockBorder& operator=(const TmbTopRoundedBlockBorder&) = delete;

  void Paint(const views::View& view, gfx::Canvas* canvas) override {
    gfx::RectF bounds(view.GetLocalBounds());
    bounds.Inset(0.5f);
    const SkVector radii[4] = {
        {top_radius_, top_radius_},
        {top_radius_, top_radius_},
        {0.0f, 0.0f},
        {0.0f, 0.0f},
    };
    cc::PaintFlags flags;
    flags.setAntiAlias(true);
    flags.setStyle(cc::PaintFlags::kStroke_Style);
    flags.setStrokeWidth(1.0f);
    flags.setColor(color().ResolveToSkColor(view.GetColorProvider()));
    canvas->sk_canvas()->drawRRect(
        SkRRect::MakeRectRadii(gfx::RectFToSkRect(bounds), radii), flags);
  }

  gfx::Insets GetInsets() const override { return gfx::Insets(1); }
  gfx::Size GetMinimumSize() const override { return gfx::Size(2, 2); }
  void OnViewThemeChanged(views::View* view) override {
    if (color().IsLogical()) {
      view->SchedulePaint();
    }
  }

 private:
  float top_radius_;
};

}  // namespace

CPP
  awk -v body="$work/border" '
    !done && index($0, "AppMenuBlockButton::AppMenuBlockButton(") {
      while ((getline line < body) > 0) print line;
      close(body);
      done = 1;
    }
    { print }
    END { if (!done) exit 3 }
  ' "$button" > "$work/edit"
  copy_changed "$work/edit" "$button"
fi

if ! grep -Fq 'TMB top block buttons have rounded top corners.' "$button"; then
  sed '/const int corner_radius =/,/kActionAppMenuBlockEntryCornerRadius);/c\  // TMB top block buttons have rounded top corners.\n  const int corner_radius = 12;' \
    "$button" > "$work/edit"
  copy_changed "$work/edit" "$button"
fi

if ! grep -Fq 'gfx::RoundedCornersF(corner_radius, corner_radius, 0, 0)' "$button"; then
  sed '/SetBackground(views::CreateRoundedRectBackground(/,/kColorAppMenuBlockButtonBackground, corner_radius));/c\  // TMB top block buttons have rounded top corners only.\n  SetBackground(views::CreateRoundedRectBackground(\n      kColorAppMenuBlockButtonBackground,\n      gfx::RoundedCornersF(corner_radius, corner_radius, 0, 0), 1));' \
    "$button" > "$work/edit"
  copy_changed "$work/edit" "$button"
fi

if ! grep -Fq 'SetBorder(std::make_unique<TmbTopRoundedBlockBorder>' "$button"; then
  cat > "$work/border_set" <<'CPP'
  SetBorder(std::make_unique<TmbTopRoundedBlockBorder>(
      corner_radius_,
      is_disabled ? ui::ColorId{ui::kColorButtonBorderDisabled}
                  : ui::ColorId{kColorAppMenuBlockButtonBorder}));
CPP
  awk -v body="$work/border_set" '
    /^  SetBorder\(views::CreateRoundedRectBorder\($/ {
      while ((getline line < body) > 0) print line;
      close(body);
      skip = 1;
      next;
    }
    skip && /^                  : ui::ColorId\{kColorAppMenuBlockButtonBorder\}\)\);$/ {
      skip = 0;
      done = 1;
      next;
    }
    skip { next }
    { print }
    END { if (!done) exit 3 }
  ' "$button" > "$work/edit"
  copy_changed "$work/edit" "$button"
fi

printf 'TMB app-menu top block buttons use top margin and rounded top corners.\n'

# Builds man/figures/logo.png, the package hex logo. Run this script from the
# package root.
#
# The design abstracts the CNPJ mask `XX.XXX.XXX/XXXX-XX`: two ringed dots, a
# slash and a dash. The slash is a black seam that splits the hexagon into a
# navy and a cream field, and the name changes colour where it crosses it.
# Colours come from ekioplot. The name is set in Futura Bold, which ships
# with macOS, so the script needs a Mac with the system fonts.

library(ggplot2)

output <- file.path("man", "figures", "logo.png")

# Palette -----------------------------------------------------------------

colors <- list(
  navy = "#1E3A5F", # ekioplot blue.700
  orange = "#CF7126", # orange.400
  gold = "#D2A745", # gold.light
  teal = "#3C9E9F", # teal.400
  cream = "#EFE8DC", # ekio_brand Soft Linen
  ink = "#141414"
)

# Font --------------------------------------------------------------------

futura <- systemfonts::system_fonts() |>
  subset(family == "Futura" & style == "Bold")

if (nrow(futura) == 0) {
  cli::cli_abort("Futura Bold is not installed. This script needs macOS.")
}

systemfonts::register_font(
  "Futura Logo",
  plain = list(futura$path[1], futura$index[1])
)

# Geometry ----------------------------------------------------------------

# Coordinates are in sticker units: a pointy-top hexagon with circumradius 1
# centred on the origin. The sticker is 43.9 mm wide over 1.8 units.
sticker_mm <- c(width = 43.9, height = 50.8)
mm_per_unit <- sticker_mm[["width"]] / 1.8

hexagon <- function(r = 1) {
  angle <- (90 + 60 * 0:6) * pi / 180
  xy <- cbind(r * cos(angle), r * sin(angle))
  xy[7, ] <- xy[1, ]
  return(sf::st_sfc(sf::st_polygon(list(xy))))
}

polygon <- function(x, y) {
  xy <- cbind(c(x, x[1]), c(y, y[1]))
  return(sf::st_sfc(sf::st_polygon(list(xy))))
}

circle <- function(x0, y0, r, n = 180) {
  angle <- seq(0, 2 * pi, length.out = n)
  return(data.frame(x = x0 + r * cos(angle), y = y0 + r * sin(angle)))
}

# Concentric discs, outermost first, each a step smaller than the last.
rings <- function(x0, y0, r, fills, id) {
  steps <- seq_along(fills)
  discs <- lapply(steps, \(i) {
    disc <- circle(x0, y0, r * (1 - (i - 1) / length(fills)))
    disc$group <- paste0(id, i)
    disc$fill <- fills[i]
    return(disc)
  })
  return(do.call(rbind, discs))
}

# Text size, in mm, that makes `label` span `width` sticker units.
fit_text <- function(label, family, width) {
  width_pt <- systemfonts::string_width(label, family = family, size = 100)
  width_mm <- width_pt / 72 * 25.4
  return(100 / .pt * width * mm_per_unit / width_mm)
}

## Seam ----

# The seam runs at `seam_angle` degrees through `seam_centre`. `field` is
# everything on its left, `band` the seam itself.
seam_angle <- 62 * pi / 180
seam_centre <- c(0.08, 0.1)
seam_width <- 0.09

along <- c(cos(seam_angle), sin(seam_angle))
across <- c(-sin(seam_angle), cos(seam_angle))
seam_point <- function(s, t) seam_centre + s * along + t * across

corners <- function(points) {
  return(polygon(points[, 1], points[, 2]))
}

hex <- hexagon()
field <- rbind(
  seam_point(-3, 0),
  seam_point(3, 0),
  seam_point(3, 3),
  seam_point(-3, 3)
) |>
  corners() |>
  sf::st_intersection(hex)
band <- rbind(
  seam_point(-3, seam_width / 2),
  seam_point(3, seam_width / 2),
  seam_point(3, -seam_width / 2),
  seam_point(-3, -seam_width / 2)
) |>
  corners() |>
  sf::st_intersection(hex)

## Mask shapes ----

dots <- rbind(
  rings(-0.42, 0.33, 0.16, with(colors, c(orange, gold, navy, cream)), "a"),
  rings(-0.5, -0.45, 0.09, with(colors, c(cream, teal, cream)), "b")
)

dash <- polygon(c(0.36, 0.66, 0.66, 0.36), c(0.32, 0.32, 0.40, 0.40))

# Plot --------------------------------------------------------------------

name_size <- fit_text("empresasbr", "Futura Logo", width = 1.5)

hex_frame <- function(plot, border = TRUE) {
  if (border) {
    plot <- plot +
      geom_sf(
        data = hex,
        fill = NA,
        color = colors$ink,
        linewidth = 1.6,
        linejoin = "round"
      )
  }
  framed <- plot +
    coord_sf(
      xlim = c(-0.9, 0.9),
      ylim = c(-1.04, 1.04),
      expand = FALSE,
      datum = NA,
      clip = "off"
    ) +
    theme_void()
  return(framed)
}

logo_with_name <- function(name_color) {
  plot <- ggplot() +
    geom_sf(data = hex, fill = colors$cream, color = NA) +
    geom_sf(data = field, fill = colors$navy, color = NA) +
    geom_sf(data = band, fill = colors$ink, color = NA) +
    geom_polygon(
      data = dots,
      aes(x, y, group = group, fill = fill)
    ) +
    geom_sf(data = dash, fill = colors$orange, color = NA) +
    scale_fill_identity() +
    annotate(
      "text",
      x = 0,
      y = -0.08,
      label = "empresasbr",
      family = "Futura Logo",
      color = name_color,
      size = name_size
    )
  return(hex_frame(plot))
}

# White over the navy field and the seam, where the name turns cream.
mask <- ggplot() +
  geom_sf(data = sf::st_union(field, band), fill = "white", color = NA)
mask <- hex_frame(mask, border = FALSE)

# Render ------------------------------------------------------------------

save_png <- function(plot, path, background = "transparent") {
  ggsave(
    path,
    plot,
    width = sticker_mm[["width"]],
    height = sticker_mm[["height"]],
    units = "mm",
    dpi = 400,
    bg = background,
    device = ragg::agg_png
  )
}

layers <- tempfile(c("dark", "light", "mask"), fileext = ".png")
save_png(logo_with_name(colors$ink), layers[1])
save_png(logo_with_name(colors$cream), layers[2])
save_png(mask, layers[3], background = "black")

mask_image <- magick::image_read(layers[3]) |>
  magick::image_convert(colorspace = "gray")
light <- magick::image_read(layers[2]) |>
  magick::image_composite(mask_image, operator = "CopyOpacity")
logo <- magick::image_read(layers[1]) |>
  magick::image_composite(light)

dir.create(dirname(output), showWarnings = FALSE, recursive = TRUE)
magick::image_write(logo, output)
unlink(layers)

cli::cli_alert_success("Wrote {.path {output}}.")

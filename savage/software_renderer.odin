/*
	Savage: A from-scratch 2D graphics library


	- Coordinates: pixel units, origin top-left, y down.
		- Pixel (i, j) = square [i, i+1) x [j, j+1), centre at +0.5.
		- Target = [0, w) x [0, h).
*/
package savage
// TODO: check coord convention - a page to check that

import "core:fmt"
import "core:math"
import "core:slice"


// TODO: Learn more struct/array alignment and SIMD optimizations
// TODO: Support hexcode style color input (with u32?)
vec2 :: [2]f32
Color :: distinct [4]u8
ColorLinPremul :: distinct [4]f16

RenderTarget :: struct {
	data: []ColorLinPremul,
	w:    int,
	h:    int,
}

// ===== Color Utils ======

// TODO: @optim We could also try storing the mapping from [0, 255] -> f16/f32; SIMD
to_linear_premul :: proc(color: Color) -> ColorLinPremul {
	color_out: ColorLinPremul
	alpha := f32(color.a) / 255.0
	col: f32
	for i in 0 ..< 3 {
		col = f32(color[i]) / 255.0
		if col <= 0.04045 {
			col = col / 12.92
		} else {
			col = math.pow((col + 0.055) / 1.055, 2.4)
		}
		color_out[i] = f16(alpha * col)
	}
	color_out[3] = f16(alpha)
	return color_out
}

// TODO: @optim (number of operations); SIMD
to_srgb :: proc(color_linear: ColorLinPremul) -> Color {
	color_out: Color
	col: f32
	for i in 0 ..< 3 {
		col = f32(color_linear[i])
		if col <= 0.0031308 {
			col = 12.92 * col
		} else {
			col = 1.055 * math.pow(col, 0.4166667) - 0.055
		}
		color_out[i] = u8(clamp(col, 0.0, 1.0) * 255)
	}
	color_out.a = u8(clamp(color_linear.a, 0.0, 1.0) * 255)

	return color_out
}

mix_colors :: proc(colors: [$N]ColorLinPremul, weights: [N]f32) -> ColorLinPremul {
	color: ColorLinPremul
	for i in 0 ..< N {
		color = color + colors[i] * f16(weights[i])
	}
	return color
}

// TODO: @optim SIMD can help here?
blend_color :: proc(color_bot: ColorLinPremul, color_top: ColorLinPremul) -> ColorLinPremul {
	color_out: ColorLinPremul
	return color_top + (1.0 - color_top.a) * color_bot
}

clear_render_target :: proc(color: ColorLinPremul, target: ^RenderTarget) {
	for &pixel in target.data {
		pixel = blend_color(pixel, color)
	}
}


// ===== Interpolators ======

Interpolator :: struct {
	val: f32,
	dx:  f32,
	dy:  f32,
}

interp_increment_x :: proc(interp: ^Interpolator) {
	interp.val += interp.dy
}

interp_decrement_x :: proc(interp: ^Interpolator) {
	interp.val -= interp.dy
}

interp_increment_y :: proc(interp: ^Interpolator) {
	interp.val -= interp.dx
}

interp_decrement_y :: proc(interp: ^Interpolator) {
	interp.val += interp.dx
}

interp_update_xy :: proc(interp: ^Interpolator, x: f32, y: f32) {
	interp.val += x * interp.dy - y * interp.dx
}


color_pixel :: proc(x: int, y: int, color: ColorLinPremul, target: ^RenderTarget) {
	if x >= 0 && x < target.w {
		if y >= 0 && y < target.h {
			loc := x + y * target.w
			target.data[loc] = blend_color(target.data[loc], color)
		}
	}
}


//
// draw_polyline :: proc(polyline: Polyline, style: Style, target_buffer: ^Buffer) {
// 	for i in 0 ..< len(polyline.points) - 1 {
// 		rasterize_line(
// 			polyline.points[i],
// 			polyline.points[i + 1],
// 			style.stroke_color,
// 			target_buffer,
// 		)
// 	}
// }
//
// draw_triangle :: proc(triangle: Triangle, style: Style, target_buffer: ^Buffer) {
// 	// FIXME: visible misalignment b/w borders and fill
// 	pts := triangle.points
// 	rasterize_triangle(pts, style.fill_color, target_buffer)
// 	rasterize_line(pts[0], pts[1], style.stroke_color, target_buffer)
// 	rasterize_line(pts[1], pts[2], style.stroke_color, target_buffer)
// 	rasterize_line(pts[2], pts[0], style.stroke_color, target_buffer)
// }
//
// draw_rect :: proc(rect: Rect, style: Style, target_buffer: ^Buffer) {
// 	// FIXME: top and bottom edges are often extended towards left by 1px
// 	p0: vec2 = rect.position
// 	p1: vec2 = {rect.position.x + rect.dimension.x, rect.position.y}
// 	p2: vec2 = {rect.position.x, rect.position.y + rect.dimension.y}
// 	p3: vec2 = {rect.position.x + rect.dimension.x, rect.position.y + rect.dimension.y}
// 	triangle1: [3]vec2 = {p0, p1, p3}
// 	triangle2: [3]vec2 = {p0, p2, p3}
//
// 	rasterize_triangle({p0, p1, p3}, style.fill_color, target_buffer)
// 	rasterize_triangle({p0, p2, p3}, style.fill_color, target_buffer)
// 	rasterize_line(p0, p1, style.stroke_color, target_buffer)
// 	rasterize_line(p0, p2, style.stroke_color, target_buffer)
// 	rasterize_line(p2, p3, style.stroke_color, target_buffer)
// 	rasterize_line(p1, p3, style.stroke_color, target_buffer)
// }
//
// draw_rect_fill_only :: proc(rect: Rect, style: Style, target_buffer: ^Buffer) {
// 	p0: vec2 = rect.position
// 	p1: vec2 = {rect.position.x + rect.dimension.x, rect.position.y}
// 	p2: vec2 = {rect.position.x, rect.position.y + rect.dimension.y}
// 	p3: vec2 = {rect.position.x + rect.dimension.x, rect.position.y + rect.dimension.y}
// 	triangle1: [3]vec2 = {p0, p1, p3}
// 	triangle2: [3]vec2 = {p0, p2, p3}
//
// 	rasterize_triangle({p0, p1, p3}, style.fill_color, target_buffer)
// 	rasterize_triangle({p0, p2, p3}, style.fill_color, target_buffer)
// }
//
// BEZIER_SUBDIV_TOLERANCE :: 0.25
//
//
// draw_curve_bezier_casteljau :: proc(
// 	control_points: [4]vec2,
// 	style: Style,
// 	target_buffer: ^Buffer,
// ) {
// 	// Reference: https://agg.sourceforge.net/antigrain.com/research/adaptive_bezier/
// 	//            Paul De Casteljau's Divide and Conquer based method
// 	// TODO: control color should be in the style with a bool
// 	// TODO: think about the performance
// 	// TODO: degenerate curves handling (add tests)
// 	// TODO: decouple geometry processing from rasterization
// 	//		 (this proc should only about geometry processing)
//
// 	p1 := control_points[0]
// 	p2 := control_points[1]
// 	p3 := control_points[2]
// 	p4 := control_points[3]
//
// 	// Calculate mid points
// 	p12, p23, p34, p123, p234, p1234: vec2
// 	p12 = {(p1.x + p2.x) / 2, (p1.y + p2.y) / 2}
// 	p23 = {(p2.x + p3.x) / 2, (p2.y + p3.y) / 2}
// 	p34 = {(p3.x + p4.x) / 2, (p3.y + p4.y) / 2}
// 	p123 = {(p12.x + p23.x) / 2, (p12.y + p23.y) / 2}
// 	p234 = {(p23.x + p34.x) / 2, (p23.y + p34.y) / 2}
// 	p1234 = {(p123.x + p234.x) / 2, (p123.y + p234.y) / 2}
//
// 	// Estimate error
// 	d41: vec2 = {p4.x - p1.x, p4.y - p1.y}
// 	// d2, d3 is the dist. b/w p2, p3 and the line (p1, p4)
// 	d2 := math.abs((p2.x - p4.x) * d41.y - (p2.y - p4.y) * d41.y)
// 	d3 := math.abs((p3.x - p4.x) * d41.y - (p3.y - p4.y) * d41.y)
//
// 	// Draw control points
// 	control_color: Color = {60, 60, 100, 255}
// 	pt_size: f32 = 0.25
// 	rasterize_line(p1, p2, control_color, target_buffer)
// 	rasterize_line(p2, p3, control_color, target_buffer)
// 	rasterize_line(p3, p4, control_color, target_buffer)
// 	rasterize_line(p12, p23, control_color, target_buffer)
// 	rasterize_line(p23, p34, control_color, target_buffer)
// 	rasterize_line(p123, p234, control_color, target_buffer)
//
// 	is_flat_enough :=
// 		(d2 + d3) * (d2 + d3) < BEZIER_SUBDIV_TOLERANCE * (d41.x * d41.x + d41.y * d41.y)
// 	if is_flat_enough {
// 		rasterize_line(p1, p1234, style.stroke_color, target_buffer)
// 		rasterize_line(p1234, p4, style.stroke_color, target_buffer)
// 	} else {
// 		draw_curve_bezier_casteljau({p1, p12, p123, p1234}, style, target_buffer)
// 		draw_curve_bezier_casteljau({p1234, p234, p34, p4}, style, target_buffer)
// 	}
// }
//
// draw_curve_bezier_basic :: proc(control_points: [4]vec2, style: Style, target_buffer: ^Buffer) {
// 	// Reference: https://agg.sourceforge.net/antigrain.com/research/adaptive_bezier/
// 	// TODO: control color should be in the style
// 	p1 := control_points[0]
// 	p2 := control_points[1]
// 	p3 := control_points[2]
// 	p4 := control_points[3]
//
// 	// Draw control points
// 	control_color: Color = {60, 60, 100, 255}
// 	rasterize_line(p1, p2, control_color, target_buffer)
// 	rasterize_line(p2, p3, control_color, target_buffer)
// 	rasterize_line(p3, p4, control_color, target_buffer)
//
// 	// Curve length estimation for determining step size
// 	dx1 := p2.x - p1.x
// 	dy1 := p2.y - p1.y
// 	dx2 := p3.x - p2.x
// 	dy2 := p3.y - p2.y
// 	dx3 := p4.x - p3.x
// 	dy3 := p4.y - p3.y
//
// 	len :=
// 		math.sqrt(dx1 * dx1 + dy1 * dy1) +
// 		math.sqrt(dx2 * dx2 + dy2 * dy2) +
// 		math.sqrt(dx3 * dx3 + dy3 * dy3)
// 	num_steps := int(len * 0.25)
// 	fmt.printfln("[Draw_Bezier_Basic]: Length: %.2f, Num steps: %d", len, num_steps)
// 	dt: f32 = 1.0 / f32(num_steps)
//
// 	// Draw the curve
// 	t, t2, t3, tm, tm2, tm3: f32
// 	p_prev := p1
// 	p_curr: vec2
// 	for i in 0 ..< num_steps {
// 		t += dt
// 		t2 = t * t
// 		t3 = t2 * t
// 		tm = 1 - t
// 		tm2 = tm * tm
// 		tm3 = tm2 * tm
// 		p_curr.x = tm3 * p1.x + 3 * t * tm2 * p2.x + 3 * t2 * tm * p3.x + t3 * p4.x
// 		p_curr.y = tm3 * p1.y + 3 * t * tm2 * p2.y + 3 * t2 * tm * p3.y + t3 * p4.y
// 		rasterize_line(p_prev, p_curr, style.stroke_color, target_buffer)
// 		p_prev = p_curr
// 	}
// }

ActiveEdge :: struct {
	edge:           [2]vec2,
	edge_id:        int, // remove if not needed except for debugging
	x_intersection: f32,
	inverse_slope:  f32,
}

// Get x value at some y and inverse slope for an edge \
// Note: It assumes that the edge is not horizontal
get_edge_params :: proc(end_points: [2]vec2, y: f32) -> (x: f32, slope_inv: f32) {
	p1, p2 := end_points[0], end_points[1]
	diff := p2 - p1
	slope_inv = diff.x / diff.y
	x = p1.x + (y - p1.y) * slope_inv
	return x, slope_inv
}

advance_active_edge :: proc(edge: ^ActiveEdge, dy: f32 = 1) {
	edge.x_intersection += dy * edge.inverse_slope
}

edge_miny_cmp :: proc(edge_a, edge_b: [2]vec2) -> bool {
	return min(edge_a[0].y, edge_a[1].y) < min(edge_b[0].y, edge_b[1].y)
}

edge_x_intersection_cmp :: proc(aedge_a, aedge_b: ActiveEdge) -> bool {
	return aedge_a.x_intersection < aedge_b.x_intersection
}

print_active_edge_ids :: proc(prefix: string, edges: []ActiveEdge) {
	fmt.printf("%s", prefix)
	for ae in edges {
		fmt.printf("[%d]: %.2f,", ae.edge_id, ae.x_intersection)
	}
	fmt.print("\n")
}


fill_path :: proc(
	path: []vec2,
	color: ColorLinPremul,
	target: ^RenderTarget,
	antialiasing: bool = true,
) {
	// TODO: add an enum to choose b/w traditional and the new rasterizer
	if antialiasing {
		fill_path_traditional_1d_aa(path, color, target, 15)
	} else {
		fill_path_traditional(path, color, target)
	}
}

/*
	Fill `path` with a given `color` (No Antialiasing).

	Traditional scan conversion algorithm as described in
	 "How the stb_truetype Anti-Aliased Software Rasterizer v2 Works"
	 (https://www.nothings.org/gamedev/rasterize/)
	 								by Sean Barrett
*/
fill_path_traditional :: proc(path: []vec2, color: ColorLinPremul, target: ^RenderTarget) {
	// TODO: add support for multiple contours
	// TODO: antialiasing_1d bool is useless right now, it is on by default
	n := len(path)

	// 1. gather edges
	all_edges := make([][2]vec2, n)
	defer delete(all_edges)

	edge_count: int
	for i in 0 ..< n {
		if path[i].y != path[(i + 1) % n].y { 	// skip horizontal edges
			all_edges[edge_count] = {path[i], path[(i + 1) % n]}
			edge_count += 1
		}
	}

	edges := all_edges[:edge_count]
	if edge_count == 0 do return

	// 2. sort by vertex
	slice.sort_by(edges, edge_miny_cmp)

	// 3. Move a scanline in +y direction
	min_y := math.floor(min(edges[0][0].y, edges[0][1].y))
	s_y := int(min_y)
	scanline_y := min_y + 0.5

	active_edges: [dynamic]ActiveEdge
	defer delete(active_edges)

	edge_head: int = 0
	for {
		// -> add to active edges (intersecting scanline)
		for edge_id in edge_head ..< len(edges) {
			edge := edges[edge_id]
			// if edge crosses scanline add to the list
			if edge[0].y < scanline_y || edge[1].y < scanline_y {
				x_intersection, slope_inv := get_edge_params(edge, scanline_y)
				append(
					&active_edges,
					ActiveEdge {
						edge = edge,
						edge_id = edge_id,
						x_intersection = x_intersection,
						inverse_slope = slope_inv,
					},
				)
				edge_head += 1
			} else {
				break
			}
		}
		// print_active_edge_ids("(after-add) Active Edges: ", active_edges[:])

		// -> remove edges past scanline
		#reverse for active_edge, ae_id in active_edges {
			edge := active_edge.edge
			if edge[0].y < scanline_y && edge[1].y < scanline_y {
				unordered_remove(&active_edges, ae_id)
			}
		}

		// print_active_edge_ids("(after-remove) Active Edges: ", active_edges[:])

		if len(active_edges) == 0 && edge_head >= len(edges) do break

		// -> sort active edges by their x intersection
		slice.stable_sort_by(active_edges[:], edge_x_intersection_cmp)


		// -> Compute the coverage
		// Go over the intersections & alternately flip the coverage
		coverage: bool
		x_prev: f32
		for active_edge, ae_id in active_edges {
			x_curr := active_edge.x_intersection

			if coverage {
				x1 := max(0, int(math.floor(x_prev + 0.5)))
				x2 := min(int(math.floor(x_curr + 0.5)), target.w)

				for x in x1 ..< x2 {
					// TODO: Use a slice filling operation and avoid duplicate bound checking
					color_pixel(x, s_y, color, target)
				}
			}

			// flip
			coverage = !coverage
			x_prev = x_curr
		}


		scanline_y += 1
		s_y += 1

		if s_y >= target.h {
			break
		}

		// Update x insersections of the active edges
		for &active_edge in active_edges {
			advance_active_edge(&active_edge)
		}

	}
}

/*
	Fill `path` with a given `color`
	(With 1D Anti-Aliasing & Multiple scanlines per pixel row).

	Traditional scan conversion algorithm as described in
	 "How the stb_truetype Anti-Aliased Software Rasterizer v2 Works"
	 (https://www.nothings.org/gamedev/rasterize/)
	 								by Sean Barrett
*/
fill_path_traditional_1d_aa :: proc(
	path: []vec2,
	color: ColorLinPremul,
	target: ^RenderTarget,
	scanlines_per_pixel: int = 1,
) {
	// TODO: add support for multiple contours
	// TODO: antialiasing_1d bool is useless right now, it is on by default
	n := len(path)

	// 1. gather edges
	all_edges := make([][2]vec2, n)
	defer delete(all_edges)

	edge_count: int
	for i in 0 ..< n {
		if path[i].y != path[(i + 1) % n].y { 	// skip horizontal edges
			all_edges[edge_count] = {path[i], path[(i + 1) % n]}
			edge_count += 1
		}
	}

	edges := all_edges[:edge_count]
	if edge_count == 0 do return

	// 2. sort by vertex
	slice.sort_by(edges, edge_miny_cmp)

	// 3. Move a scanline in +y direction
	min_y := math.floor(min(edges[0][0].y, edges[0][1].y))
	scan_inc: f32 = 1 / f32(scanlines_per_pixel)
	s_y := int(min_y)
	scanline_y := min_y + 0.5 * scan_inc
	scanline_idx: int

	// TODO: take allocator as parameter
	scanline_coverage := make([]f32, target.w)
	defer delete(scanline_coverage)

	active_edges: [dynamic]ActiveEdge
	defer delete(active_edges)

	edge_head: int = 0
	for {
		// -> add to active edges (intersecting scanline)
		for edge_id in edge_head ..< len(edges) {
			edge := edges[edge_id]
			// if edge crosses scanline add to the list
			if edge[0].y < scanline_y || edge[1].y < scanline_y {
				x_intersection, slope_inv := get_edge_params(edge, scanline_y)
				append(
					&active_edges,
					ActiveEdge {
						edge = edge,
						edge_id = edge_id,
						x_intersection = x_intersection,
						inverse_slope = slope_inv,
					},
				)
				edge_head += 1
			} else {
				break
			}
		}
		// print_active_edge_ids("(after-add) Active Edges: ", active_edges[:])

		// -> remove edges past scanline
		#reverse for active_edge, ae_id in active_edges {
			edge := active_edge.edge
			if edge[0].y < scanline_y && edge[1].y < scanline_y {
				unordered_remove(&active_edges, ae_id)
			}
		}

		// print_active_edge_ids("(after-remove) Active Edges: ", active_edges[:])

		if len(active_edges) == 0 && edge_head >= len(edges) do break

		// -> sort active edges by their x intersection
		slice.stable_sort_by(active_edges[:], edge_x_intersection_cmp)


		// -> Compute the coverage
		// Go over the intersections & alternately flip the coverage
		coverage: f32 = 0.0
		x_prev: f32
		for active_edge, ae_id in active_edges {
			x_curr := active_edge.x_intersection
			// x_curr = min(x_curr, f32(target.w))

			x_curr_floor := math.floor(x_curr)
			ix_curr_floor := int(x_curr_floor)
			ix_curr_ceil := int(math.ceil(x_curr))

			x_prev_ceil := math.ceil(x_prev)
			ix_prev_floor := int(math.floor(x_prev))
			ix_prev_ceil := int(x_prev_ceil)

			// 			if debug_cond {
			// 				fmt.printfln(
			// 					"[Scanline: %.2f] [%d, %.2f , %d] -> [%d, %.2f , %d]",
			// 					scanline_y,
			// 					ix_prev_floor,
			// 					x_prev,
			// 					ix_prev_ceil,
			// 					ix_curr_floor,
			// 					x_curr,
			// 					ix_curr_ceil,
			// 				)
			// 			}
			//
			// skip the points in left of view
			if x_curr_floor < 0 {
				coverage = 1.0 - coverage
				x_prev = x_curr
				continue
			}

			if x_prev >= f32(target.w) {
				coverage = 1.0 - coverage
				x_prev = x_curr
				continue
			}

			// TODO: simplify further if possible
			// TODO: are all these checks necessary here
			if x_curr_floor < x_prev_ceil {
				// both in same pixel
				//  - fill x_prev -> x_curr (partial)
				scanline_coverage[ix_curr_floor] += coverage * (x_curr - x_prev)
			} else if x_curr_floor >= x_prev_ceil {
				// TODO: do not spend time adding zero
				//  - fill x_prev -> x_prev_ceil (partial)
				if ix_prev_floor >= 0 && ix_prev_floor < target.w {
					scanline_coverage[ix_prev_floor] += coverage * (x_prev_ceil - x_prev)
				}
				//  - fill x_prev_ceil -> x_floor (full pixels)
				for x in ix_prev_ceil ..= ix_curr_floor - 1 {
					if x >= 0 && x < target.w {
						scanline_coverage[x] += coverage
					}
				}
				//  - fill x_floor -> x_curr (full pixels)
				if ix_curr_floor >= 0 && ix_curr_floor < target.w {
					scanline_coverage[ix_curr_floor] += coverage * (x_curr - x_curr_floor)
				}
			}

			// flip
			coverage = 1.0 - coverage
			x_prev = x_curr
		}

		// -> Advance every active edge to next scanline
		scanline_y += scan_inc
		scanline_idx += 1

		// - flush if all subscanlines are done for a row
		// curr_row := int(math.round(scanline_y))
		if scanline_idx == scanlines_per_pixel {
			for x in 0 ..< target.w {
				coverage := scanline_coverage[x] * scan_inc
				color_pixel(x, s_y, color * f16(coverage), target)
			}
			slice.zero(scanline_coverage)
			s_y += 1
			scanline_idx = 0
			scanline_y = f32(s_y) + 0.5 * scan_inc
		}

		if int(scanline_y) >= target.h {
			break
		}

		for &active_edge in active_edges {
			advance_active_edge(&active_edge, dy = scan_inc)
		}

	}
}


// Hairline Rasterization (Two-Point Antialiasing)
rasterize_hariline_wu :: proc(p1: vec2, p2: vec2, color: ColorLinPremul, target: ^RenderTarget) {
	// TODO: @optim Ensure we aren't doing computations when off-screen
	target_w, target_h := target.w, target.h

	// sort by x-coord & offset by 0.5 to work in space
	//    where pixel centers are at integer coordinates
	x1, y1, x2, y2: f32
	if p1.x < p2.x {
		x1, y1 = p1.x - 0.5, p1.y - 0.5
		x2, y2 = p2.x - 0.5, p2.y - 0.5
	} else {
		x1, y1 = p2.x - 0.5, p2.y - 0.5
		x2, y2 = p1.x - 0.5, p1.y - 0.5
	}
	dx := x2 - x1
	dy := y2 - y1

	if dx == 0 && dy == 0 do return

	loc: int
	slope, intercept: f32
	x_start, x_end: int
	y_i, y_i_low, y_i_high: f32
	d_a: f16
	color_low, color_high: ColorLinPremul
	is_x_dominant := (dx >= dy && dy > 0) || (dx >= -dy && dy < 0)
	if is_x_dominant {
		slope = dy / dx
		intercept = y1 - slope * x1
		x_start = int(math.floor(x1))
		x_end = int(math.ceil(x2))
	} else {
		slope = dx / dy
		intercept = x1 - slope * y1
		if dy > 0 {
			x_start = clamp(int(math.floor(y1)), 0, target_h - 1)
			x_end = clamp(int(math.floor(y2)), 0, target_h - 1)
		} else {
			x_start = clamp(int(math.floor(y2)), 0, target_h - 1)
			x_end = clamp(int(math.floor(y1)), 0, target_h - 1)
		}
	}
	for x_i in x_start ..= x_end {
		y_i = slope * f32(x_i) + intercept
		y_i_low = math.floor(y_i)
		y_i_high = y_i_low + 1
		d_a = f16(y_i - y_i_low)
		color_high = color * d_a
		color_low = color * (1 - d_a)
		if is_x_dominant {
			color_pixel(x_i, int(y_i_low), color_low, target)
			color_pixel(x_i, int(y_i_high), color_high, target)
		} else {
			color_pixel(int(y_i_low), x_i, color_low, target)
			color_pixel(int(y_i_high), x_i, color_high, target)
		}
	}
}

// Hairline Rasterization (Bresenham's incremental approach - No Antialiasing)
rasterize_hairline_bresenham :: proc(
	p0: vec2,
	p1: vec2,
	color: ColorLinPremul,
	target: ^RenderTarget,
) {
	// TODO: See if we can shorten the cases by using symmetry in a better manner
	target_w, target_h := target.w, target.h

	// sort by x-coord
	x0, y0, x1, y1: f32
	if p0.x < p1.x {
		x0, y0 = p0.x, p0.y
		x1, y1 = p1.x, p1.y
	} else {
		x0, y0 = p1.x, p1.y
		x1, y1 = p0.x, p0.y
	}
	dx := x1 - x0
	dy := y1 - y0

	// // pixel centers assumed to be integer
	x_start := int(math.round(x0 - 0.5)) // nearest pixel center
	y_start := int(math.round(y0 - 0.5)) // nearest pixel center
	x_end := int(math.round(x1 - 0.5)) // nearest pixel center
	y_end := int(math.round(y1 - 0.5)) // nearest pixel center

	// implicit line equation: f_a * x + f_b * y + f_c = 0
	f_a: f32 = y0 - y1
	f_b: f32 = x1 - x0
	f_c: f32 = x0 * y1 - x1 * y0
	loc: int
	if dx >= dy && dy > 0 { 	// Case1: slope in (0, 1], x-dominant
		y := y_start
		for x in x_start ..= x_end {
			color_pixel(x, y, color, target)
			// evaluate the midpoint b/w two next candidates
			val := f_a * (f32(x) + 1.0) + f_b * (f32(y) + 0.5) + f_c
			if val < 0 {
				y += 1
			}
		}
	} else if dy > dx && dy > 0 { 	// case2: slope in (1, +inf)
		x := x_start
		for y in y_start ..= y_end {
			color_pixel(x, y, color, target)
			// evaluate the midpoint b/w two next candidates
			val := f_a * (f32(x) + 0.5) + f_b * (f32(y) + 1.0) + f_c
			if val >= 0 {
				x += 1
			}
		}
	} else if dx >= -dy && dy <= 0 { 	// case3: slope in [-1, 0)
		y := y_start
		for x in x_start ..= x_end {
			color_pixel(x, y, color, target)
			// evaluate the midpoint b/w two next candidates
			val := f_a * (f32(x) + 1.0) + f_b * (f32(y) - 0.5) + f_c
			if val >= 0 {
				y -= 1
			}
		}
	} else if dx < -dy && dy <= 0 { 	// case4: slope in (-inf, -1)
		x := x_start
		for y := y_start; y >= y_end; y -= 1 { 	// decreasing order
			color_pixel(x, y, color, target)
			// evaluate the midpoint b/w two next candidates
			val := f_a * (f32(x) + 0.5) + f_b * (f32(y) - 1.0) + f_c
			if val < 0 {
				x += 1
			}
		}
	}
}


half_plane :: struct {
	line_eqn_a:     f32,
	line_eqn_b:     f32,
	line_eqn_c:     f32,
	reference_sign: bool,
}


// merge with get_half_plane_simple
get_half_plane_simple :: proc(line: [2]vec2) -> half_plane {
	x1, y1 := line[0].x, line[0].y
	x2, y2 := line[1].x, line[1].y
	hp_test: half_plane = {
		line_eqn_a = (y2 - y1),
		line_eqn_b = -(x2 - x1),
		line_eqn_c = x2 * y1 - x1 * y2,
	}
	return hp_test
}


// TODO: remove reference_sign and make it simpler
get_half_plane :: proc(line: [2]vec2, ref_point: vec2) -> half_plane {
	x1, y1 := line[0].x, line[0].y
	x2, y2 := line[1].x, line[1].y
	hp_test: half_plane = {
		line_eqn_a = (y2 - y1),
		line_eqn_b = -(x2 - x1),
		line_eqn_c = x2 * y1 - x1 * y2,
	}
	hp_test.reference_sign =
		(hp_test.line_eqn_a * ref_point.x + hp_test.line_eqn_b * ref_point.y + hp_test.line_eqn_c <
			0)
	return hp_test
}

evaluate_half_plane :: proc(hplane: half_plane, test_point: vec2) -> f32 {
	val := hplane.line_eqn_a * test_point.x + hplane.line_eqn_b * test_point.y + hplane.line_eqn_c
	return val
}

test_half_plane :: proc(hplane: half_plane, test_point: vec2) -> bool {
	val := hplane.line_eqn_a * test_point.x + hplane.line_eqn_b * test_point.y + hplane.line_eqn_c
	return (val < 0) == hplane.reference_sign
}


// TODO: use proper polymorphism and/or merge with the one color one
// TODO: get more clarity about the coordinate system (where are the pixel centers etc.)
// TODO: Recheck the ownership convention (top-left ownership rule)
rasterize_triangle_3colors :: proc(
	points: [3]vec2,
	colors: [3]ColorLinPremul,
	target: ^RenderTarget,
) {
	// Reference: "A Parallel Algorithm for Polygon Rasterization" by _Juan Pineda_
	w, h := target.w, target.h

	p1 := points[0]
	p2 := points[1]
	p3 := points[2]

	// Bounding box
	x_min := int(math.floor(min(p1.x, p2.x, p3.x)))
	x_max := int(math.floor(max(p1.x, p2.x, p3.x)))
	y_min := int(math.ceil(min(p1.y, p2.y, p3.y)))
	y_max := int(math.ceil(max(p1.y, p2.y, p3.y)))

	// check and correct the winding if necessary
	points := points
	ef1_at_p3 := (p3.x - p2.x) * (p2.y - p1.y) - (p3.y - p2.y) * (p2.x - p1.x)
	if ef1_at_p3 < 0 {
		points[0], points[1] = points[1], points[0]
	}


	// Start from the top-most point
	p_start: [2]int
	p_start.y = target.h
	for v in points {
		if int(v.y) <= p_start.y {
			p_start.x = int(math.round(v.x))
			p_start.y = int(math.round(v.y))
		}
	}


	edge_fn_interps: [3]Interpolator

	// initialize edge function interpolators
	for v1, i in points {
		v2 := points[(i + 1) % 3]
		e_interp := &edge_fn_interps[i]

		e_interp.dx = v2.x - v1.x
		e_interp.dy = v2.y - v1.y
		e_interp.val =
			(f32(p_start.x) - v2.x) * e_interp.dy - (f32(p_start.y) - v2.y) * e_interp.dx
	}

	// Set interpolators for barycentric coordinates
	area, area_inv: f32
	for e_interp, i in edge_fn_interps {
		v_idx := (i + 2) % 3
		v3 := points[v_idx]
		if i == 0 {
			// compute area for barycentric interpolation
			area =
				e_interp.val +
				(v3.x - f32(p_start.x)) * e_interp.dy -
				(v3.y - f32(p_start.y)) * e_interp.dx
		}
	}
	if area <= 0 do return
	area_inv = 1 / area

	// Traverse the pixels
	p_center, p: [2]int
	val_at_center: [3]f32
	is_inside: bool
	bary_coords: [3]f32
	// traverse down the center-line
	// TODO: Do not check outside the target
	p = p_start
	center_shift_x: int
	for p.y <= y_max {

		// Save value at center
		p_center = p
		for interp, i in edge_fn_interps {
			val_at_center[i] = interp.val
		}
		// Go in the -> right direction
		for p.x <= x_max {
			p.x += 1
			// test p
			is_inside = true
			for &interp, i in edge_fn_interps {
				interp_increment_x(&interp)
				bary_coords[i] = interp.val * area_inv
				is_inside &&= interp.val >= 0
			}
			if is_inside {
				color := mix_colors(colors, bary_coords.yzx)
				color_pixel(p.x, p.y, color, target)
			} else {
				break
			}
		}

		// Come back to the <-|-> center
		p = p_center
		for &interp, i in edge_fn_interps {
			interp.val = val_at_center[i]
		}

		// Go in the <- left direction
		// TODO: factor out the code for testing the point and color compute from here
		for p.x >= x_min {
			p.x -= 1
			// test p
			is_inside = true
			for &interp, i in edge_fn_interps {
				interp_decrement_x(&interp)
				bary_coords[i] = interp.val * area_inv
				is_inside &&= interp.val >= 0
			}
			if is_inside {
				color := mix_colors(colors, bary_coords.yzx)
				color_pixel(p.x, p.y, color, target)
			} else {
				break
			}
		}

		// Come back to the center
		p = p_center
		for &interp, i in edge_fn_interps {
			interp.val = val_at_center[i]
		}

		// Go down & Compute shift
		center_shift_x = 0
		p.y += 1
		for &interp in edge_fn_interps {
			interp_increment_y(&interp)
			// compute center line shift if we ended up outside
			if interp.val < 0 {
				if interp.dy > 0 {
					center_shift_x = int(math.ceil(-interp.val / interp.dy))
				} else if interp.dy < 0 {
					center_shift_x = int(math.floor(-interp.val / interp.dy))
				}
			}
		}

		// Shift the center line & test
		p.x += center_shift_x
		// test p
		is_inside = true
		for &interp, i in edge_fn_interps {
			interp_update_xy(&interp, f32(center_shift_x), 0)
			bary_coords[i] = interp.val * area_inv
			is_inside &&= interp.val >= 0
		}
		if is_inside {
			color := mix_colors(colors, bary_coords.yzx)
			color_pixel(p.x, p.y, color, target)
		}
	}
}

rasterize_triangle :: proc(points: [3]vec2, color: ColorLinPremul, target: ^RenderTarget) {

	// Reference: "A Parallel Algorithm for Polygon Rasterization" by _Juan Pineda_
	w, h := target.w, target.h


	p1 := points[0]
	p2 := points[1]
	p3 := points[2]

	// Bounding box
	x_min := int(math.floor(min(p1.x, p2.x, p3.x)))
	x_max := int(math.floor(max(p1.x, p2.x, p3.x)))
	y_min := int(math.ceil(min(p1.y, p2.y, p3.y)))
	y_max := int(math.ceil(max(p1.y, p2.y, p3.y)))

	// check and correct the winding if necessary
	points := points
	ef1_at_p3 := (p3.x - p2.x) * (p2.y - p1.y) - (p3.y - p2.y) * (p2.x - p1.x)
	if ef1_at_p3 < 0 {
		points[0], points[1] = points[1], points[0]
	}


	// Start from the top-most point
	p_start: [2]int
	p_start.y = target.h
	for v in points {
		if int(v.y) <= p_start.y {
			p_start.x = int(math.round(v.x))
			p_start.y = int(math.round(v.y))
		}
	}


	edge_fn_interps: [3]Interpolator

	// initialize edge function interpolators
	interp: ^Interpolator
	for v1, i in points {
		v2 := points[(i + 1) % 3]
		interp = &edge_fn_interps[i]
		interp.dx = v2.x - v1.x
		interp.dy = v2.y - v1.y
		interp.val = (f32(p_start.x) - v2.x) * interp.dy - (f32(p_start.y) - v2.y) * interp.dx
	}


	// Traverse the pixels
	p_center, p: [2]int
	val_at_center: [3]f32
	is_inside: bool
	// traverse down the center-line
	// TODO: Do not check outside the target
	p = p_start
	center_shift_x: int
	for p.y <= y_max {

		// Save value at center
		p_center = p
		for interp, i in edge_fn_interps {
			val_at_center[i] = interp.val
		}
		// Go in the -> right direction
		for p.x <= x_max {
			p.x += 1
			// test p
			is_inside = true
			for &interp in edge_fn_interps {
				interp.val += interp.dy
				is_inside &&= interp.val >= 0
			}
			if is_inside {
				color_pixel(p.x, p.y, color, target)
			} else {
				break
			}
		}

		// Come back to the <-|-> center
		p = p_center
		for &interp, i in edge_fn_interps {
			interp.val = val_at_center[i]
		}

		// Go in the <- left direction
		for p.x >= x_min {
			p.x -= 1
			// test p
			is_inside = true
			for &interp in edge_fn_interps {
				interp.val -= interp.dy
				is_inside &&= interp.val >= 0
			}
			if is_inside {
				color_pixel(p.x, p.y, color, target)
			} else {
				break
			}
		}

		// Come back to the center
		p = p_center
		for &interp, i in edge_fn_interps {
			interp.val = val_at_center[i]
		}

		// Go down & Compute shift
		center_shift_x = 0
		p.y += 1
		for &interp in edge_fn_interps {
			interp.val -= interp.dx
			if interp.val < 0 {
				if interp.dy > 0 {
					center_shift_x = int(math.ceil(-interp.val / interp.dy))
				} else if interp.dy < 0 {
					center_shift_x = int(math.floor(-interp.val / interp.dy))
				}
			}
		}

		// Shift the center line & test
		p.x += center_shift_x
		// test p
		is_inside = true
		for &interp in edge_fn_interps {
			interp.val += f32(center_shift_x) * interp.dy
			is_inside &&= interp.val >= 0
		}
		if is_inside {
			color_pixel(p.x, p.y, color, target)
		}
	}
}


rasterize_triangle_old :: proc(points: [3]vec2, color: ColorLinPremul, target: ^RenderTarget) {
	// edge 1
	hp1 := get_half_plane({points[0], points[1]}, points[2])
	hp2 := get_half_plane({points[1], points[2]}, points[0])
	hp3 := get_half_plane({points[2], points[0]}, points[1])

	// TODO: implement supersampling, tie-breaking,
	// TODO: @optim
	for y in 0 ..< target.h {
		for x in 0 ..< target.w {
			test_point: vec2 = {f32(x) + 0.5, f32(y) + 0.5}
			is_inside :=
				test_half_plane(hp1, test_point) &&
				test_half_plane(hp2, test_point) &&
				test_half_plane(hp3, test_point)
			if is_inside {
				color_pixel(x, y, color, target)
			}
		}
	}
}

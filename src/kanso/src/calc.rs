//! Native Rust + GTK4 Scientific & History Calculator for Kanso DE (`kanso-calc`).

use crate::ui;
use gtk4::prelude::*;
use gtk4::{Application, Box as GtkBox, Button, Grid, Label, ListBox, Orientation, ScrolledWindow};
use std::cell::RefCell;
use std::rc::Rc;

const APP_ID: &str = "org.kansode.calculator";

fn eval_expr(expr: &str) -> Result<f64, ()> {
    let s = expr
        .replace('×', "*")
        .replace('÷', "/")
        .replace('−', "-")
        .replace("π", &std::f64::consts::PI.to_string())
        .replace(' ', "");
    let chars: Vec<char> = s.chars().collect();
    let mut pos = 0usize;
    let res = parse_add(&chars, &mut pos)?;
    if pos == chars.len() && res.is_finite() {
        Ok(res)
    } else {
        Err(())
    }
}

fn parse_add(c: &[char], p: &mut usize) -> Result<f64, ()> {
    let mut v = parse_mul(c, p)?;
    while *p < c.len() && (c[*p] == '+' || c[*p] == '-') {
        let op = c[*p];
        *p += 1;
        let rhs = parse_mul(c, p)?;
        v = if op == '+' { v + rhs } else { v - rhs };
    }
    Ok(v)
}

fn parse_mul(c: &[char], p: &mut usize) -> Result<f64, ()> {
    let mut v = parse_pow(c, p)?;
    while *p < c.len() && (c[*p] == '*' || c[*p] == '/' || c[*p] == '%') {
        let op = c[*p];
        *p += 1;
        let rhs = parse_pow(c, p)?;
        v = match op {
            '*' => v * rhs,
            '/' => if rhs == 0.0 { return Err(()); } else { v / rhs },
            _ => v % rhs,
        };
    }
    Ok(v)
}

fn parse_pow(c: &[char], p: &mut usize) -> Result<f64, ()> {
    let base = parse_unary(c, p)?;
    if *p < c.len() && c[*p] == '^' {
        *p += 1;
        let exp = parse_pow(c, p)?;
        Ok(base.powf(exp))
    } else {
        Ok(base)
    }
}

fn parse_unary(c: &[char], p: &mut usize) -> Result<f64, ()> {
    if *p < c.len() && c[*p] == '-' {
        *p += 1;
        return Ok(-parse_unary(c, p)?);
    }
    if *p < c.len() && c[*p] == '+' {
        *p += 1;
        return parse_unary(c, p);
    }
    parse_primary(c, p)
}

fn parse_primary(c: &[char], p: &mut usize) -> Result<f64, ()> {
    if *p < c.len() && c[*p] == '(' {
        *p += 1;
        let v = parse_add(c, p)?;
        if *p < c.len() && c[*p] == ')' {
            *p += 1;
            return Ok(v);
        }
        return Err(());
    }
    // Named functions: sin, cos, tan, sqrt, ln, log
    let start = *p;
    while *p < c.len() && c[*p].is_ascii_alphabetic() {
        *p += 1;
    }
    if *p > start {
        let fn_name: String = c[start..*p].iter().collect();
        if fn_name == "e" {
            return Ok(std::f64::consts::E);
        }
        if *p < c.len() && c[*p] == '(' {
            *p += 1;
            let arg = parse_add(c, p)?;
            if *p < c.len() && c[*p] == ')' {
                *p += 1;
                return Ok(match fn_name.as_str() {
                    "sin" => arg.to_radians().sin(),
                    "cos" => arg.to_radians().cos(),
                    "tan" => arg.to_radians().tan(),
                    "sqrt" => arg.sqrt(),
                    "ln" => arg.ln(),
                    "log" => arg.log10(),
                    _ => return Err(()),
                });
            }
        }
        return Err(());
    }

    let nstart = *p;
    while *p < c.len() && (c[*p].is_ascii_digit() || c[*p] == '.') {
        *p += 1;
    }
    if *p == nstart {
        return Err(());
    }
    let num_str: String = c[nstart..*p].iter().collect();
    num_str.parse::<f64>().map_err(|_| ())
}

fn build_ui(app: &Application) {
    let (window, _header) = ui::build_window(app, "Kanso Calculator", 540, 460);

    let root = GtkBox::new(Orientation::Horizontal, 12);
    root.set_margin_top(12);
    root.set_margin_bottom(12);
    root.set_margin_start(12);
    root.set_margin_end(12);

    let left = GtkBox::new(Orientation::Vertical, 10);
    left.set_hexpand(true);

    let expr_lbl = Label::new(Some("0"));
    expr_lbl.add_css_class("calc-display");
    expr_lbl.set_halign(gtk4::Align::Fill);
    expr_lbl.set_xalign(1.0);
    expr_lbl.set_selectable(true);
    left.append(&expr_lbl);

    let history_list = ListBox::new();
    let expr = Rc::new(RefCell::new(String::new()));

    let grid = Grid::new();
    grid.set_row_spacing(6);
    grid.set_column_spacing(6);
    grid.set_row_homogeneous(true);
    grid.set_column_homogeneous(true);
    grid.set_vexpand(true);

    let buttons: [[(&str, &str); 5]; 5] = [
        [("sin(", "op"), ("cos(", "op"), ("(", "op"), (")", "op"), ("C", "op")],
        [("sqrt(", "op"), ("7", "n"), ("8", "n"), ("9", "n"), ("÷", "op")],
        [("log(", "op"), ("4", "n"), ("5", "n"), ("6", "n"), ("×", "op")],
        [("^", "op"), ("1", "n"), ("2", "n"), ("3", "n"), ("−", "op")],
        [("π", "op"), ("0", "n"), (".", "n"), ("⌫", "op"), ("+", "op")],
    ];

    for (r, row) in buttons.iter().enumerate() {
        for (c, (label, kind)) in row.iter().enumerate() {
            let b = Button::with_label(label);
            b.add_css_class("calc-btn");
            if *kind == "op" {
                b.add_css_class("calc-op");
            }
            let lbl = expr_lbl.clone();
            let expr_ref = expr.clone();
            let token = (*label).to_string();
            b.connect_clicked(move |_| {
                let mut e = expr_ref.borrow_mut();
                match token.as_str() {
                    "C" => e.clear(),
                    "⌫" => {
                        e.pop();
                    }
                    t => e.push_str(t),
                }
                lbl.set_text(if e.is_empty() { "0" } else { e.as_str() });
            });
            grid.attach(&b, c as i32, r as i32, 1, 1);
        }
    }

    let eq_btn = Button::with_label("=");
    eq_btn.add_css_class("calc-btn");
    eq_btn.add_css_class("calc-eq");
    {
        let lbl = expr_lbl.clone();
        let expr_ref = expr.clone();
        let hist = history_list.clone();
        eq_btn.connect_clicked(move |_| {
            let input = expr_ref.borrow().clone();
            if input.is_empty() {
                return;
            }
            match eval_expr(&input) {
                Ok(v) => {
                    let formatted = if (v - v.round()).abs() < 1e-10 {
                        format!("{}", v.round() as i64)
                    } else {
                        format!("{:.8}", v).trim_end_matches('0').trim_end_matches('.').to_string()
                    };
                    let item = Label::new(Some(&format!("{input} = {formatted}")));
                    item.set_halign(gtk4::Align::Start);
                    item.set_margin_top(4);
                    item.set_margin_bottom(4);
                    hist.prepend(&item);
                    *expr_ref.borrow_mut() = formatted.clone();
                    lbl.set_text(&formatted);
                }
                Err(()) => lbl.set_text("Error"),
            }
        });
    }
    left.append(&grid);
    left.append(&eq_btn);

    let right = ui::make_card("History", None);
    right.set_size_request(180, -1);
    let hist_scroll = ScrolledWindow::builder().vexpand(true).child(&history_list).build();
    right.append(&hist_scroll);

    root.append(&left);
    root.append(&right);
    window.set_child(Some(&root));
    window.present();
}

pub fn run() -> i32 {
    ui::run_non_unique(APP_ID, "kanso-calc", build_ui)
}

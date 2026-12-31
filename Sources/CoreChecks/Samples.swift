/// A small file in every language, and what is found in it: the first token of some kinds, and all symbols with their lines.
/// The odd words in them are places where languages have gone wrong before.
let samples: [(file: String, code: String, tokens: [String], symbols: String)] = [
    ("CMakeLists.txt", #"""
    cmake_minimum_required(VERSION 3.1) # c
    #[[ long
    ]]
    add_executable(app main.c "${X} y")
    function(go x)
      set(A ${B})
    endfunction()
    """#, ["comment:# c", #"string:""#, "definition:app", "keyword:cmake_minimum_required", "variable:${X}"],
     "target app 4-4 | function go 5-7"),
    ("COMMIT_EDITMSG", #"""
    Title here

    Body text
    Signed-off-by: x
    # c
    """#, ["comment:# c", "property:Signed-off-by", "heading:Title here"],
     ""),
    ("Cargo.toml", #"""
    title = "x" # c
    [package]
    name = 'C:\'
    a.b = 1
    [[bin]]
    s = """
    [no]
    """
    d = { x = 1, y = true }
    """#, ["comment:# c", #"string:"x""#, "property:title", "constant:true", "number:1"],
     "key title 1-1 | table package 2-4 | table bin 5-9"),
    ("Dockerfile.dev", #"""
    # c
    FROM --platform=x node:20 AS build
    ENV A=1 B="x $C"
    RUN npm ci \
      # c
      && echo 'x'
    COPY --from=build /a /b
    CMD ["node", "a.js"]
    FROM nginx
    """#, ["comment:# c", "string:node:20", "definition:build", "keyword:FROM", "property:--platform=x"],
     "stage build 2-8 | stage nginx 9-9"),
    ("Makefile", #"""
    CC := gcc # c
    FILES = a \
      b
    .PHONY: all
    all: $(FILES) | dir
    	@echo "a $(CC)" # c
    	gcc -o $@ $<
    ifeq ($(X),1)
    include x.mk
    endif
    clean:
    	rm -f *.o
    """#, ["comment:# c", #"string:"a "#, "definition:all", "keyword:ifeq", "variable:CC"],
     "variable CC 1-1 | variable FILES 2-2 | target all 5-10 | target clean 11-12"),
    ("a.R", #"""
    add.one <- function(x, y = TRUE) {
      z %in% c("a") # c
    }
    pi <- 3
    """#, ["comment:# c", #"string:"a""#, "definition:add.one", "keyword:function", "constant:TRUE"],
     "function add.one 1-3"),
    ("a.adb", #"""
    procedure Hello is
    begin
       Put_Line ("a"); -- c
    end Hello;
    """#, ["comment:-- c", #"string:"a""#, "definition:Hello", "keyword:procedure"],
     "function Hello 1-4"),
    ("a.adoc", #"""
    = Title
    :toc: x
    == Sub
    ----
    code
    ----
    // c
    """#, ["comment:----", "string:code", "property::toc:", "heading:= Title"],
     "heading Title 1-7 | heading Sub 3-7"),
    ("a.asm", #"""
    ; c
    section .text
    main:
        mov eax, 0x1 ; c
        call foo
    """#, ["comment:; c", "definition:main", "keyword:section", "number:0x1", "type:eax"],
     "label main 3-5"),
    ("a.astro", #"""
    ---
    import X from './x'
    const a = 1
    ---
    <X b={a} c="d">{list.map((x) => <li>{x}</li>)}</X>
    <style lang="scss">.a { $x: 1; }</style>
    """#, ["comment:---", "string:'./x'", "keyword:import", "variable:$x", "attribute:{"],
     "constant a 3-3 | selector .a 6-6"),
    ("a.bat", #"""
    @echo off
    REM comment
    :: also
    set X=1
    :label
    echo %X%
    """#, ["comment::: also", "definition::label", "keyword:echo", "variable:%X%", "number:1"],
     ""),
    ("a.bicep", #"""
    param loc string = 'x'
    resource sa 'Microsoft.Storage@2021' = {
      name: 'a${loc}'
    }
    """#, ["string:'x'", "definition:loc", "keyword:param", "property:name", "type:string"],
     "parameter loc 1-1 | resource sa 2-4"),
    ("a.blade.php", #"""
    {{-- c --}}
    @if ($x == ')') <b>{{ $y }}</b> a@b.c @endif
    """#, ["comment:{{-- c --}}", "string:')'", "keyword:@if", "variable:$x", "attribute:{{"],
     ""),
    ("a.clj", #"""
    (ns app.core (:require [a.b :as c]))
    (defn add-one! "doc" [x]
      (let [y 1] (map inc x))) ; c
    (def pi 3.14)
    """#, ["comment:; c", #"string:"doc""#, "definition:app.core", "keyword:ns", "constant::require"],
     "namespace app.core 1-1 | function add-one! 2-3"),
    ("a.cob", #"""
           IDENTIFICATION DIVISION.
           PROGRAM-ID. HELLO.
          * c
           DISPLAY "a" *> c
    """#, ["comment:* c", #"string:"a""#, "definition:HELLO", "keyword:IDENTIFICATION"],
     "program HELLO 2-4"),
    ("a.cr", #"""
    class Foo
      def go(x : Int32)
        "a #{x}"
      end
    end
    """#, [#"string:"a "#, "definition:Foo", "keyword:class", "type:Int32"],
     "class Foo 1-5 | function go 2-4"),
    ("a.cshtml", #"""
    @model Foo
    @if (x) { <b>@y</b> }
    """#, ["keyword:@model", "variable:@y", "tag:b"],
     ""),
    ("a.css", #"""
    :root { --a: #fff; }
    /* c */
    a:hover, .b > #c[d="e"] { color: rgb(1 2 3 / 50%) !important; background: url(http://x); }
    @media (min-width: 10px) { .x { margin: -1.5em var(--a); } }
    @keyframes spin { from { x: 1 } }
    """#, ["comment:/* c */", #"string:"e""#, "definition:spin", "keyword::root", "variable:--a"],
     #"selector :root 1-1 | selector a:hover, .b > #c[d="e"] 3-3 | selector .x 4-4 | keyframes spin 5-5 | selector from 5-5"#),
    ("a.cue", #"""
    #Def: { name: string, n: 1 }
    x: "a \(name)"
    """#, [#"string:"a "#, "property:name", "number:1", "type:#Def"],
     ""),
    ("a.d", #"""
    module x; class A { void go(int a) { } } // c
    """#, ["comment:// c", "definition:x", "keyword:module", "type:void"],
     "module x 1-1 | class A 1-1 | function go 1-1"),
    ("a.dart", #"""
    class Home extends StatelessWidget {
      @override
      Widget build(BuildContext c) {
        setState(() { x = 1; });
        return Text('a ${b['c']} $d');
      }
    }
    void main() async { test('x', () {}); }
    """#, ["string:'a ", "definition:Home", "keyword:class", "variable:$d", "attribute:@override"],
     "class Home 1-7 | function build 3-6 | function main 8-8 | test x 8-8"),
    ("a.diff", #"""
    diff --git a/x.sql b/x.sql
    index 1..2 100644
    --- a/x.sql
    +++ b/x.sql
    @@ -1,3 +1,3 @@ func x
     same
    --- old
    +++ new
     last
    diff --git a/y b/y
    """#, ["comment:index 1..2 100644", "attribute:@@ -1,3 +1,3 @@", "function:func x", "heading:diff --git a/x.sql b/x.sql", "added:+++ new"],
     "file x.sql 1-9 | file y 10-10"),
    ("a.dot", #"""
    digraph G { a -> b [label="x"]; } // c
    """#, ["comment:// c", #"string:"x""#, "definition:G", "keyword:digraph"],
     "graph G 1-1"),
    ("a.ejs", #"""
    <% if (x) { %><b><%= y %></b><% } %>
    """#, ["keyword:if", "attribute:<%", "tag:b"],
     ""),
    ("a.el", #"""
    ;; c
    (defun my-fn (x)
      "doc" (setq y 'z))
    (defvar foo 1)
    """#, ["comment:;; c", #"string:"doc""#, "definition:my-fn", "keyword:defun", "number:1"],
     "function my-fn 2-3"),
    ("a.elm", #"""
    module Main exposing (..)
    type Msg
        = Inc | Dec
    type alias Model = { count : Int }
    update : Msg -> Model
    update msg = { count = 1 } -- c
    """#, ["comment:-- c", "definition:Main", "keyword:module", "number:1", "type:Inc"],
     "module Main 1-1 | type Msg 2-3 | type Model 4-4 | function update 5-5"),
    ("a.erb", #"""
    <% if x %><b c="<%= y %>"><%# c %></b><% end %>
    """#, ["comment:<%# c %>", #"string:""#, "keyword:if", "attribute:<%", "property:c"],
     ""),
    ("a.erl", #"""
    -module(foo).
    -define(X, 1).
    add(A, B) when A > 1 ->
        io:format("~p", [?X]), % c
        #rec{a = 'x y'};
    add(_, _) -> ok.
    """#, ["comment:% c", #"string:"~p""#, "definition:foo", "keyword:module", "constant:?X"],
     "module foo 1-1 | macro X 2-2 | function add 3-6"),
    ("a.ex", #"""
    defmodule App.User do
      @moduledoc """
      doc #{x}
      """
      def valid?(u, opts \\ []) do
        %{name: "a #{u.name}", k: :atom} |> go(~r/a"b/i)
      end
      defp x, do: ~w[a b]
      test "adds" do
      end
    end
    """#, [#"string:""""#, "definition:User", "keyword:defmodule", "attribute:@moduledoc", "property:name"],
     "module User 1-11 | function valid? 5-7 | function x 8-8 | test adds 9-10"),
    ("a.f90", #"""
    program main
      integer :: x ! c
      call foo('it''s')
    end program main
    subroutine foo(a)
    end subroutine
    """#, ["comment:! c", "string:'it''s'", "definition:main", "keyword:program", "function:foo"],
     "program main 1-4 | function foo 5-6"),
    ("a.feature", #"""
    Feature: Login
      # c
      Scenario: Works
        Given a "user" with 3 x
    """#, ["comment:# c", #"string:"user""#, "keyword:Feature:", "number:3", "heading:Login"],
     "feature Login 1-4 | scenario Works 3-4"),
    ("a.fish", #"""
    function hi --description 'x'
        echo "a $argv" # c
    end
    """#, ["comment:# c", "string:'x'", "definition:hi", "keyword:function", "variable:$argv"],
     "function hi 1-3"),
    ("a.fs", #"""
    module App.Core
    // c
    let add x y = $"{x} a"
    type User = { Name: string }
    """#, ["comment:// c", #"string:$""#, "definition:Core", "keyword:module", "type:Name"],
     "module Core 1-1 | function add 3-3 | type User 4-4"),
    ("a.glsl", #"""
    #version 330
    uniform vec3 x;
    void main() { gl_FragColor = vec4(x, 1.0); }
    """#, ["definition:main", "keyword:uniform", "attribute:#version", "number:330", "type:vec3"],
     "function main 3-3"),
    ("a.gradle", #"""
    plugins { id 'java' }
    def v = "1.${x}"
    task hello { doLast { println 'x' } }
    """#, ["string:'java'", "definition:hello", "keyword:def"],
     "variable v 2-2 | task hello 3-3"),
    ("a.graphql", #"""
    type User @key(fields: "id") {
      id: ID! # c
      posts(first: Int): [Post]
    }
    query Get($id: ID!) { user(id: $id) { name } }
    """#, ["comment:# c", #"string:"id""#, "definition:User", "keyword:type", "variable:$id"],
     "type User 1-4 | query Get 5-5"),
    ("a.haml", #"""
    %div.a{ x: 1 }
      -# c
      = name
    """#, ["comment:-# c", "property:x", "number:1", "type:.a", "tag:div"],
     ""),
    ("a.hbs", #"""
    {{!-- c --}}
    <a x="{{y}}">{{#if z}}b{{/if}}</a>
    """#, ["comment:{{!-- c --}}", #"string:""#, "keyword:if", "attribute:{{", "property:x"],
     ""),
    ("a.hs", #"""
    module Data.Foo (x) where
    {- a {- b -} c -}
    data Tree a = Leaf | Node a
    foldl' :: (a -> b) -> a
    foldl' f x' = case x' of 'a' -> "s" -- c
      where y = 1
    main :: IO ()
    main = pure ()
    """#, ["comment:{- a {- b -} c -}", "string:'a'", "definition:Foo", "keyword:module", "constant:IO"],
     "module Foo 1-1 | type Tree 3-3 | function foldl' 4-4 | function main 7-7"),
    ("a.html", #"""
    <!DOCTYPE html>
    <a href="x" title='y'>it's</a>
    <script>
    const f = () => 1 // </b>
    </script>
    <script type="text/x-template"><b></script>
    <!-- c -->
    """#, ["comment:// </b>", #"string:"x""#, "definition:f", "keyword:const", "property:html"],
     "function f 4-4"),
    ("a.http", #"""
    ### Get it
    GET http://x/y
    Accept: json

    {"a": 1}
    ###
    POST http://z
    """#, ["string:http://x/y", "keyword:GET", "property:Accept", "number:1", "heading:### Get it"],
     "request Get it 1-6 | request POST http://z 7-7"),
    ("a.ini", #"""
    ; c
    top = 1
    [main]
    name = it's fine ; c
    on = true
    """#, ["comment:; c", "property:top", "constant:true", "number:1", "heading:[main]"],
     "key top 2-2 | section main 3-5"),
    ("a.jinja", #"""
    {# c #}
    {% if x == 'a' %}<b>{{ x|upper }}</b>{% endif %}
    """#, ["comment:{# c #}", "string:'a'", "keyword:if", "attribute:{%", "tag:b"],
     ""),
    ("a.jl", #"""
    #= a #= b =# c =#
    function add(x::Int) where T
        "a $(x + 1) $x"
    end
    struct P; x; end
    @inline sq(x) = x^2
    """#, ["comment:#= a #= b =# c =#", #"string:"a "#, "definition:add", "keyword:function", "variable:$x"],
     "function add 2-4 | struct P 5-5"),
    ("a.json5", #"""
    { // c
      "a": {"b": [1, -2.5e3, true]},
      c: 'x',
      /* c */ "d": null
    }
    """#, ["comment:// c", "string:'x'", #"property:"a""#, "constant:true", "number:1"],
     "key a 2-2 | key c 3-3 | key d 4-4"),
    ("a.jsonnet", #"""
    local f(x) = x + 1;
    { a: 'b', "c": self.a } // c
    """#, ["comment:// c", "string:'b'", "definition:f", "keyword:local", "property:a"],
     "function f 1-1"),
    ("a.liquid", #"""
    {% assign x = 'don' %} isn't {{ x | upcase }}
    """#, ["string:'don'", "keyword:assign", "attribute:{%"],
     ""),
    ("a.m", #"""
    #import <Foundation/Foundation.h>
    @interface Foo : NSObject
    @property (nonatomic) NSString *s;
    - (void)run:(int)x with:(id)y;
    @end
    @implementation Foo
    - (NSString *)run:(int)x with:(id)y {
        return @"a"; // c
    }
    @end
    """#, ["comment:// c", "string:<Foundation/Foundation.h>", "definition:Foo", "keyword:@interface", "attribute:#import"],
     "interface Foo 2-3 | function run 4-4 | function run 7-9"),
    ("a.metal", #"""
    kernel void go(device float *a [[buffer(0)]]) { a[0] = 1.0; }
    """#, ["definition:go", "keyword:kernel", "number:0", "function:buffer", "type:void"],
     "function go 1-1"),
    ("a.ml", #"""
    (* a (* b *) *)
    let rec add x y = x + y
    let pi = 3.14
    type 'a tree = Leaf | Node of 'a
    module M = struct
      let f x = 'c'
    end
    """#, ["comment:(* a (* b *) *)", "string:'c'", "definition:add", "keyword:let", "variable:'a"],
     "function add 2-2 | variable pi 3-3 | type tree 4-4 | module M 5-7 | function f 6-6"),
    ("a.mmd", #"""
    flowchart LR
      %% c
      A[text] --> B
    """#, ["comment:%% c", "keyword:flowchart", "constant:LR"],
     ""),
    ("a.move", #"""
    module a::b {
        struct Coin has key { v: u64 }
        public fun mint(x: u64): Coin { Coin { v: 1 } }
    }
    """#, ["definition:b", "keyword:module", "number:1", "type:u64"],
     "module b 1-4 | struct Coin 2-2 | function mint 3-3"),
    ("a.nim", #"""
    #[ a #[ b ]# ]#
    type Foo = object
    proc add*(x: int): string =
      let y = "a" # c
      result = y
    """#, ["comment:#[ a #[ b ]# ]#", #"string:"a""#, "definition:Foo", "keyword:type", "type:int"],
     "type Foo 2-2 | function add 3-5"),
    ("a.nix", #"""
    { pkgs ? import <x> {} }: # c
    let name = "a ${pkgs.x}"; in {
      buildInputs = [ 1 ];
      s = ''
        echo "${name}"
      '';
    }
    """#, ["comment:# c", #"string:"a "#, "keyword:import", "property:buildInputs", "number:1"],
     ""),
    ("a.org", #"""
    * Title
    ** Sub
    #+BEGIN_SRC python
    def x(): pass
    #+END_SRC
    # c
    """#, ["comment:#+BEGIN_SRC python", "definition:x", "keyword:def", "heading:* Title"],
     "heading Title 1-6 | heading Sub 2-6"),
    ("a.pas", #"""
    program Hello;
    { c }
    procedure Run(x: Integer);
    begin
      writeln('it''s');
    end;
    begin
    end.
    """#, ["comment:{ c }", "string:'it''s'", "definition:Hello", "keyword:program", "function:writeln"],
     "program Hello 1-1 | function Run 3-6"),
    ("a.pl", #"""
    package My::Mod;
    use strict; # c
    sub run {
        my ($x, @y) = @_;
        if ($x =~ m/a"b/ && s{a}{b}g) { print "x $x{a}\n"; }
        my %h = (a => 1); $#y; my @w = qw(a b);
        print <<"EOT";
    don't $x
    EOT
    }
    =pod

    doc's

    =cut
    sub after { y => 1 }
    """#, ["comment:# c", #"string:m/a"b/"#, "definition:Mod", "keyword:package", "variable:$x"],
     "package Mod 1-1 | function run 3-10 | function after 16-16"),
    ("a.prisma", #"""
    model User {
      id Int @id @default(autoincrement())
      name String?
    }
    """#, ["definition:User", "keyword:model", "attribute:@id", "function:autoincrement", "type:Int"],
     "model User 1-4"),
    ("a.proto", #"""
    syntax = "proto3";
    message User { string name = 1; } // c
    service Api { rpc Get(User) returns (User); }
    """#, ["comment:// c", #"string:"proto3""#, "definition:User", "keyword:syntax", "number:1"],
     "message User 2-2 | service Api 3-3 | rpc Get 3-3"),
    ("a.ps1", #"""
    <# c #>
    function Get-Item2 { param($x)
      Write-Host "a $x $(Get-Date)" # c
      if ($x -eq 'it''s') { }
    }
    """#, ["comment:<# c #>", #"string:"a "#, "definition:Get-Item2", "keyword:function", "variable:$x"],
     "function Get-Item2 2-5"),
    ("a.pug", #"""
    doctype html
    div.a#b(x="1")
      // c
        more
      if x
      p= name
      | text
    """#, ["comment:// c", #"string:"1""#, "keyword:doctype", "property:x", "type:.a"],
     ""),
    ("a.purs", #"""
    module Main where
    main :: Effect Unit
    main = log "x"
    """#, [#"string:"x""#, "definition:Main", "keyword:module", "type:Effect"],
     "module Main 1-1 | function main 2-2"),
    ("a.rkt", #"""
    #lang racket
    (define (add x) (+ x 1)) ; c
    (define y "s")
    """#, ["comment:; c", #"string:"s""#, "definition:add", "keyword:define", "constant:#lang"],
     "function add 2-2 | function y 3-3"),
    ("a.rst", #"""
    Title
    =====

    .. code-block:: python

    Sub
    ---
    Some ``code``.
    .. comment
    """#, ["comment:.. comment", "string:python", "keyword:.. code-block::", "heading:Title"],
     "heading Title 1-9 | heading Sub 6-9"),
    ("a.scala", #"""
    object Main extends App {
      def run[A](x: Int): Unit = { println(s"a ${x + 1} $x") }
      case class User(name: String)
      val y = """a "b" """
    }
    """#, [#"string:s"a "#, "definition:Main", "keyword:object", "variable:$x", "number:1"],
     "object Main 1-5 | function run 2-2 | class User 3-3"),
    ("a.scss", #"""
    // it's
    $x: 1px;
    @mixin go($a) { &:hover { b: $a; } }
    .a#{$x} { @include go(1); .b { c: d } }
    """#, ["comment:// it's", "definition:go", "keyword:@mixin", "variable:$x", "property:b"],
     "mixin go 3-3 | selector &:hover 3-3 | selector .a#{$x} 4-4 | selector .b 4-4"),
    ("a.sol", #"""
    contract Token is ERC20 {
        mapping(address => uint256) public bal; // c
        event Sent(address a);
        function send(address to) external returns (bool) { return true; }
    }
    """#, ["comment:// c", "definition:Token", "keyword:contract", "constant:ERC20", "type:address"],
     "contract Token 1-5 | event Sent 3-3 | function send 4-4"),
    ("a.sv", #"""
    module top #(parameter W = 8) (input clk);
      `define X 1
      always_ff @(posedge clk) q <= 4'b0; // c
    endmodule
    """#, ["comment:// c", "definition:top", "keyword:module", "attribute:`define", "number:8"],
     "module top 1-4"),
    ("a.svelte", #"""
    <script lang="ts">
      export let name: string;
      function go() { return 1 }
    </script>
    {#if name}<p class="a {name}" on:click={() => go()}>it's {name}</p>{/if}
    <style>
    p { color: #fff; }
    </style>
    """#, [#"string:"ts""#, "definition:go", "keyword:export", "attribute:{", "property:lang"],
     "function go 3-3 | selector p 7-7"),
    ("a.tcl", #"""
    proc add {x} { puts "a $x" } ;# c
    """#, ["comment:# c", #"string:"a "#, "definition:add", "keyword:proc", "variable:$x"],
     "function add 1-1"),
    ("a.tex", #"""
    % c
    \documentclass[a4]{article}
    \section{Intro \emph{x}}
    Don't $x^2$ 100\% (see) \\
    \subsection*{Two}
    """#, ["comment:% c", "string:$x^2$", #"keyword:\section"#, #"constant:\%"#, #"function:\documentclass"#],
     #"heading Intro \emph{x} 3-5 | heading Two 5-5"#),
    ("a.tf", #"""
    resource "aws_s3_bucket" "logs" {
      bucket = "a-${var.name}-${lookup(x, "y")}" # c
      tags = { Name = true }
      lifecycle { ignore = [1] }
      p = <<-EOT
        don't
      EOT
    }
    variable "x" { type = string }
    locals {
      a = 1
    }
    """#, ["comment:# c", #"string:"aws_s3_bucket""#, "keyword:resource", "attribute:<<-EOT", "property:bucket"],
     "resource aws_s3_bucket.logs 1-8 | variable x 9-9 | locals locals 10-12"),
    ("a.thrift", #"""
    struct A { 1: string x }
    service S { void go() }
    """#, ["definition:A", "keyword:struct", "number:1", "function:go", "type:string"],
     "struct A 1-1 | service S 2-2"),
    ("a.typ", #"""
    = Title
    #let f(x) = x + 1
    Don't let it be. #f(2) $x$ // c
    == Two
    """#, ["comment:// c", "string:$x$", "definition:f", "keyword:let", "heading:= Title"],
     "heading Title 1-4 | function f 2-4 | heading Two 4-4"),
    ("a.vb", #"""
    ' c
    Public Class Foo
        Public Sub Run(x As Integer)
            Dim s = "a ""b"""
        End Sub
    End Class
    """#, ["comment:' c", #"string:"a ""b""""#, "definition:Foo", "keyword:Public", "type:Integer"],
     "class Foo 2-6 | function Run 3-5"),
    ("a.vhd", #"""
    entity foo is
      port (a : in std_logic); -- c
    end entity;
    architecture rtl of foo is
    begin
      x <= '0' when a'event else "01";
    end;
    """#, ["comment:-- c", #"string:"01""#, "definition:foo", "keyword:entity", "number:0"],
     "entity foo 1-3 | architecture rtl 4-7"),
    ("a.vim", #"""
    " c
    function! s:Go(x) abort
      let g:a = 'it''s' " c
    endfunction
    """#, [#"comment:" c"#, "string:'it''s'", "definition:s:Go", "keyword:function"],
     "function s:Go 2-4"),
    ("a.vue", #"""
    <template>
      <div :class="{ a: 1 }" @click="go(1)" class="x">{{ name + 'x' }}</div>
    </template>
    <script setup lang="ts">
    const x: number = 1
    function go() {}
    </script>
    <style scoped lang="scss">
    .a { &:hover { color: $red; } }
    </style>
    """#, [#"string:"x""#, "definition:go", "keyword:const", "variable:$red", "attribute:{{"],
     "constant x 5-5 | function go 6-6 | selector .a 9-9 | selector &:hover 9-9"),
    ("a.wat", #"""
    (module ;; c
      (func $add (param $x i32) i32.add))
    """#, ["comment:;; c", "definition:add", "keyword:module", "variable:$x", "type:i32"],
     "function add 2-2"),
    ("a.wgsl", #"""
    struct V { @location(0) p: vec4<f32> };
    @vertex fn main(x: V) -> f32 { return 1.0; } // c
    """#, ["comment:// c", "definition:V", "keyword:struct", "attribute:@location", "number:0"],
     "struct V 1-1 | function main 2-2"),
    ("a.xml", #"""
    <?xml version="1.0"?>
    <!-- c -->
    <a:b x="1">text's<![CDATA[ <x> ]]></a:b>
    """#, ["comment:<!-- c -->", #"string:"1.0""#, "property:version", "tag:xml"],
     ""),
    ("a.yaml", #"""
    # c
    name: CI
    on: [push, "x"]
    jobs:
      build:
        runs-on: ${{ matrix.os }}
        steps:
          - uses: a/b@v1 # c
          - run: |
              echo "hi $X"
              exit 1
            env: {A: 1, "b": true}
      test: &t
        needs: *build
        d: 'it''s
          more'
    x: >-
      folded: no
    y: don't
    """#, ["comment:# c", #"string:"x""#, "keyword:-", "variable:${{ matrix.os }}", "property:name"],
     "key name 2-2 | key on 3-3 | key jobs 4-16 | job build 5-12 | job test 13-16 | key x 17-19 | key y 19-19"),
    ("a.zig", #"""
    const std = @import("std"); // c
    pub fn add(a: i32, b: u8) i32 {
        const s =
            \\multi "line"
        ;
        return a + 'c';
    }
    const P = struct { x: f32 };
    test "adds" { try x(); }
    """#, ["comment:// c", #"string:"std""#, "definition:add", "keyword:const", "attribute:@import"],
     "constant std 1-1 | function add 2-7 | constant P 8-8 | test adds 9-9"),
    ("b.m", #"""
    function y = add(x)
    % comment
    y = x' * 2; s = 'text'; z = [1 2]';
    end
    """#, ["comment:% comment", "string:'text'", "definition:add", "keyword:function", "number:2"],
     "function add 1-1"),
    ("git-rebase-todo", #"""
    pick abc123 Title
    # c
    """#, ["comment:# c", "keyword:pick", "constant:abc123"],
     ""),
    ("go.mod", #"""
    module x.y/z
    go 1.2 // c
    """#, ["comment:// c", "keyword:module", "number:1.2"],
     ""),
    ("nginx.conf", #"""
    worker_processes 1;
    http {
      server {
        listen 80; # c
        location /api { proxy_pass http://$host; }
      }
    }
    """#, ["comment:# c", "keyword:http", "variable:$host", "number:1"],
     "http http 2-7 | location /api 5-5"),
    ("a.c", #"""
    #include <stdio.h>
    #define MAX(a, b) \
       ((a) > (b))
    #define GUARD
    struct user;
    struct user { int id; };
    typedef struct { int a; } Point;
    static struct user *find(int id);
    struct user *u = 0;
    int
    main (int argc, char **argv)
    {
      FOREACH(x, y) { }
      printf("a\
    b", 1'000);
      return 0;
    }
    """#, ["string:<stdio.h>", "definition:MAX", "keyword:struct", "attribute:#include", "number:0"],
     "macro MAX 2-2 | struct user 6-6 | type Point 7-7 | function main 11-17"),
    ("a.cpp", #"""
    namespace a::b {
    class EXPORT Foo : public Bar {
      Foo(int a) : x(a) { }
      void go() const override { auto s = R"x(a )" b)x"; }
      template <typename T> T get();
    };
    enum class Color { RED };
    }
    void A::go() const {
      while (x) { }
    }
    """#, [#"string:R"x(a )" b)x""#, "definition:b", "keyword:namespace", "constant:RED", "function:Foo"],
     "namespace b 1-8 | class Foo 2-6 | function go 4-4 | class Color 7-7 | function go 9-11"),
    ("a.cs", #"""
    namespace A.B;
    [Serializable]
    public record struct P(int X);
    public class C : D {
        public string S => $"a {x:N2} {{b}} {y["k"]}";
        string v = @"C:\"; string w = """a "b" """;
        public async Task<int> Go<T>(int a) where T : class {
            if (a) { Foo(x); }
            return await Bar(1);
        }
    }
    """#, [#"string:$"a "#, "definition:B", "keyword:namespace", "constant:N2", "number:1"],
     "namespace B 1-1 | struct P 3-3 | class C 4-11 | function Go 7-10"),
    ("a.go", #"""
    package main
    import "fmt"
    const (
    	A = iota
    	B
    )
    type Repo struct {
    	x int `json:"a\"`
    }
    var p = `C:\`
    func (r *Repo) Save(x int) error {
    	return nil
    }
    func Map[T any](x T) {}
    """#, [#"string:"fmt""#, "definition:Repo", "keyword:package", "constant:A", "type:int"],
     "constant A 4-4 | constant B 5-5 | type Repo 7-9 | variable p 10-10 | function Save 11-13 | function Map 14-14"),
    ("a.kt", #"""
    import a.b.C
    class HomeViewModel(val x: Int) : VM() {
        fun String.toSlug() = "${this} $x"
        fun <T> List<T>.foo(): Int {
            ProfileCard(user) { }
            return 1
        }
    }
    data class D(val a: Int)
    enum class E { A }
    fun interface F { fun go() }
    object O
    """#, [#"string:""#, "definition:HomeViewModel", "keyword:import", "variable:$x", "number:1"],
     "class HomeViewModel 2-8 | function toSlug 3-3 | function foo 4-7 | class D 9-9 | class E 10-10 | interface F 11-11 | function go 11-11 | object O 12-12"),
    ("a.lua", #"""
    --[==[ long
    ]] still ]==]
    local M = {}
    function M.setup(x)
      local s = [[a
    b]]
      return function() end
    end
    M.go = function() end
    function M:open() end
    """#, ["comment:--[==[ long", "string:[[a", "definition:setup", "keyword:local", "type:M"],
     "function setup 4-8 | function go 9-9 | function open 10-10"),
    ("a.md", #"""
    ---
    title: x
    ---
    # Title
    Run it:
    ```npm install```
    then `x` and [a](http://b)
    ~~~~ts {1}
    const x = `a`
    # no
    ~~~~
    ## Two
    - item
    """#, ["comment:---", "string:```npm install```", "keyword:const", "variable:http://b", "property:title"],
     "heading Title 4-13 | heading Two 12-13"),
    ("a.php", #"""
    <html><?php if ($x): ?><b class="<?= $a['b'] ?>"><?php endif ?>
    <?php
    #[Attr]
    final class A extends B {
        public function go(?int $x): ?string { return <<<EOT
          hi {$x->y} $z
          EOT; }
    }
    function f() { return "a $b[0]"; } // x ?>
    <p>text's</p>
    """#, ["comment:// x ", #"string:""#, "definition:A", "keyword:if", "variable:$x"],
     "class A 4-8 | function go 5-7 | function f 9-9"),
    ("a.py", #"""
    from dataclasses import dataclass
    @dataclass(frozen=True)
    class Item(Base):
        """doc
    text"""
        name: str = f"a {self.x!r:>{w}} {{no}} {d['k']}"
        @property
        async def go(self,
            a=1,
        ) -> int:
            return re.match(rb"\d", x) @ y

    def f(): pass
    match x:
        case 1: ...
    match = 3
    type A = int
    MAX_SIZE = 0x1F + 1e-5
    """#, [#"string:"""doc"#, "definition:Item", "keyword:from", "attribute:@dataclass", "constant:True"],
     "class Item 3-11 | function go 8-11 | function f 13-13 | type A 17-17"),
    ("a.rb", #"""
    class A::B < C
      attr_reader :name, :x
      def self.import(x) = 1
      def valid?
        x = <<~SQL
          select '#{name}' don't
        SQL
        %w[a b].each { |y| y / 2 }
        puts "a #{b ? "c" : :d} e" if x =~ /a"b/
      end
      def run(a: 1, b:)
        if a then b end
      end
    end
    describe "thing" do
      it "works" do
      end
    end
    """#, ["string:      select '", "definition:B", "keyword:class", "variable:#{name}", "attribute:<<~SQL"],
     "class B 1-14 | function import 3-3 | function valid? 4-10 | function run 11-13 | test thing 15-18 | test works 16-17"),
    ("a.rs", ##"""
    #![allow(x)]
    #[derive(Debug, Clone)]
    pub struct S<'a, T: Foo> { x: &'a str }
    /* a /* b */ c */
    impl<'a> S<'a> {
        pub fn new(c: char) -> Self { let s = r#"a "quoted" \"#; println!("{}", 'x'); let y = '\n'; S { x: s } }
    }
    macro_rules! foo { () => {} }
    fn after() {}
    """##, ["comment:/* a /* b */ c */", ##"string:r#"a "quoted" \"#"##, "definition:S", "keyword:pub", "variable:'a"],
     "struct S 3-3 | function new 6-6 | function after 9-9"),
    ("a.sh", #"""
    #!/bin/bash
    cut -d' ' -f3 | awk -F':' '{print $2}' # yes
    FOO="a ${x#y} $(echo "in $B" | wc -l) c"
    cat <<EOF > out
    don't $FOO "x
    EOF
    build() {
      if [ "$1" = x ]; then echo don\'t; fi
      for f in *.txt; do rm -f "$f"; done
    }
    echo ${#arr[@]} $# $((1 << 3))
    case $x in a) go;; esac
    function two { :; }
    """#, ["comment:#!/bin/bash", "string:' '", "definition:build", "keyword:if", "variable:FOO"],
     "variable FOO 3-3 | function build 7-10 | function two 13-13"),
    ("a.sql", #"""
    create or replace function pub.f(a int) returns text as $$
    begin select 'x'; end
    $$ language sql;
    select * from t where a like 'x\' escape '\' and "b" = 1;
    CREATE TABLE IF NOT EXISTS "public"."users" (id int, type text);
    alter table x add constraint y;
    """#, ["string:'x'", "definition:pub.f", "keyword:create", "attribute:$$", "number:1"],
     "function pub.f 1-3 | table public.users 5-5"),
    ("a.swift", ##"""
    import class UIKit.UIView
    import Foundation
    class LogStore {
        @State private var x = "a \(b + "c \(d)") e"
        let r = #"raw \n \#(x) "#
        func a() -> Int { """
          multi \(x) "q"
          """ }
    }
    #if DEBUG
    extension Foo.Bar: Baz {}
    #endif
    struct S { func ==(a: Int) {} }
    """##, [#"string:"a "#, "definition:LogStore", "keyword:import", "attribute:@State", "constant:DEBUG"],
     "class LogStore 3-9 | function a 6-8 | extension Bar 11-11 | struct S 13-13"),
    ("a.tsx", #"""
    import type Foo, { type User, getUsers } from "./users"
    @Injectable({ x: 1 })
    export default class Table<T> extends Base {
      private name?: string = `hi ${this.name + `n ${1}`} there`
      handle = async (e: Event) => { a / b / c }
      get size(): number { return x.replace(/`([^`]+)`/g, "") / 2 }
      render() {
        const cb = useCallback((a) => a, [])
        return (
          <div className="x" onClick={() => go()} {...rest}>
            Don't worry {users.map((u) => <li key={u.id}>{u.name}</li>)}
            <Foo.Bar a='1' /> text // no
            <></>
          </div>
        )
      }
    }
    type Role = 'a' | 'b'
    registerRoutes(app)
    try { x() } catch {}
    const total = items.reduce((a, b) => a + b)
    export const add = <T,>(a: T): T => a
    function sm(p) { return `<url>${p.map((q) => `<a>${q}</a>`)}</url>` }
    const o = { default: 1, class: 2, run() { }, go: async () => { } }
    switch (x) { case FOO: break; default: y() }
    describe("Table", () => {
      it('renders // rows', async () => {
      })
    })
    interface P { type: string; from: number }
    """#, [#"string:"./users""#, "definition:Table", "keyword:import", "attribute:@Injectable", "property:x"],
     "class Table 3-17 | function handle 5-5 | function size 6-6 | function render 7-16 | type Role 18-18 | constant total 21-21 | function add 22-22 | function sm 23-23 | constant o 24-24 | function go 24-24 | test Table 26-29 | test renders // rows 27-28 | interface P 30-30"),
    (".editorconfig", #"""
    root = true
    [*.md]
    indent_size = 2
    """#, ["property:root", "constant:true", "number:2", "heading:[*.md]"],
     "key root 1-1 | section *.md 2-3"),
    (".env.local", #"""
    # c
    export KEY="a b"
    X=1 # c
    """#, ["comment:# c", #"string:"a b""#, "keyword:export", "property:KEY", "number:1"],
     "key KEY 2-2 | key X 3-3"),
    (".gitignore", #"""
    # c
    *.log
    !keep
    """#, ["comment:# c", "removed:!keep"],
     ""),
]

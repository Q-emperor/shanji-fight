extends RefCounted

enum E { A, B }

class Inner extends RefCounted:
	var v := 7

var field := 3

func hi() -> String:
	return "base"

func call_derived() -> String:
	return derived_only()

static func tag() -> String:
	return "TAG"

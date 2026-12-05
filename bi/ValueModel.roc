# Gradient-boosted regression trees exported by benchmarks/bi_fit.py.
# A split sends x to the left child when x[feature] <= threshold.
ValueModel := {}.{
	Node : { feature : I64, threshold : F64, left : U64, right : U64, value : F64 }
	Model : { cell : Str, names : List(Str), base : F64, trees : List(List(Node)) }

	predict : Model, List(F64) -> F64
	predict = |m, x| {
		var $sum = m.base
		for tree in m.trees {
			var $i = 0.U64
			while True {
				node = tree.get($i) ?? crash "Broken tree"
				if node.feature < 0 {
					$sum = $sum + node.value
					break
				}
				v = x.get(node.feature.to_u64_wrap()) ?? crash "Missing feature"
				$i = if v <= node.threshold {
					node.left
				} else {
					node.right
				}
			}
		}
		$sum
	}

	words : Str -> List(Str)
	words = |line| line.split_on(" ").keep_if(|w| !w.is_empty())

	number : Str -> Try(F64, Str)
	number = |s| F64.from_str(s).map_err(|_| "Invalid number ${s}")

	count : Str -> Try(U64, Str)
	count = |s| U64.from_str(s).map_err(|_| "Invalid count ${s}")

	# A bundle is any number of model texts, one after another.
	parse_bundle : Str -> Try(Dict(Str, Model), Str)
	parse_bundle = |text| {
		lines = text.split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty())
		var $models = Dict.empty()
		var $i = 0.U64
		while $i < lines.len() {
			if lines.get($i) != Ok("bimodel 1") {
				return Err("Expected bimodel 1 at line ${($i + 1).to_str()}")
			}
			cell = match lines.get($i + 1).map_ok(words) {
				Ok(["cell", name]) => name
				_ => return Err("Expected cell")
			}
			n = match lines.get($i + 2).map_ok(words) {
				Ok(["features", k]) => count(k)?
				_ => return Err("Expected features")
			}
			names = match lines.get($i + 3).map_ok(words) {
				Ok(["names", joined]) => joined.split_on(",")
				_ => return Err("Expected names")
			}
			if names.len() != n {
				return Err("Feature count mismatch in ${cell}")
			}
			base = match lines.get($i + 4).map_ok(words) {
				Ok(["base", b]) => number(b)?
				_ => return Err("Expected base")
			}
			n_trees = match lines.get($i + 5).map_ok(words) {
				Ok(["trees", t]) => count(t)?
				_ => return Err("Expected trees")
			}
			$i = $i + 6
			var $trees = List.with_capacity(n_trees)
			for _ in (0.U64).until(n_trees) {
				k = match lines.get($i).map_ok(words) {
					Ok(["tree", c]) => count(c)?
					_ => return Err("Expected tree in ${cell}")
				}
				$i = $i + 1
				var $nodes = List.with_capacity(k)
				for _ in (0.U64).until(k) {
					node = match lines.get($i).map_ok(words) {
						Ok([f, t, l, r, v]) => {
							feature = I64.from_str(f) ?? return Err("Invalid feature index")
							if feature >= 0 {
								if feature.to_u64_wrap() >= n {
									return Err("Feature index out of range in ${cell}")
								}
								left = count(l)?
								right = count(r)?
								if left >= k or right >= k {
									return Err("Child index out of range in ${cell}")
								}
								{ feature, threshold: number(t)?, left, right, value: 0 }
							} else {
								{ feature: -1, threshold: 0, left: 0, right: 0, value: number(v)? }
							}
						}
						_ => return Err("Expected node line in ${cell}")
					}
					$nodes = $nodes.append(node)
					$i = $i + 1
				}
				$trees = $trees.append($nodes)
			}
			if lines.get($i) != Ok("end") {
				return Err("Expected end of ${cell}")
			}
			$i = $i + 1
			$models = $models.insert(cell, { cell, names, base, trees: $trees })
		}
		Ok($models)
	}
}

expect {
	text = "bimodel 1\ncell c\nfeatures 2\nnames a,b\nbase 0.5\ntrees 2\ntree 3\n0 1.5 1 2 0\n-1 0 -1 -1 -0.25\n-1 0 -1 -1 0.25\ntree 1\n-1 0 -1 -1 0.125\nend\n"
	match ValueModel.parse_bundle(text) {
		Ok(models) => match models.get("c") {
			Ok(m) => ValueModel.predict(m, [1, 0]) == 0.375 and ValueModel.predict(m, [1.5, 0]) == 0.375 and ValueModel.predict(m, [2, 0]) == 0.875
			Err(_) => False
		}
		Err(_) => False
	}
}

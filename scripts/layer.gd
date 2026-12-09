extends Node2D
## 背景 / 地面 / エフェクトの描画レイヤー。z_index で敵・プレイヤーとの前後関係を固定する
## (親ノードの _draw を Y ソートに混ぜると、画面上側のキャラが床の下に隠れるため別ノードにしている)

var main
var kind := ""

func _draw() -> void:
	if main != null:
		main.draw_layer(self, kind)

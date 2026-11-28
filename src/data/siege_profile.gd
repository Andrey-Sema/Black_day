class_name SiegeProfile
extends RefCounted
## Read-only statistics shared by a siege device, defensive emplacement or trap.

var id: StringName
var title: String
var mode: StringName
var hp: int
var speed: float
var reach: float
var damage: int
var period: int
var cover: float = 1.0
var wood: bool
var splash: float
var flight: int
var gold_cost: int = 0  ## Optional campaign override of the standard tower price.

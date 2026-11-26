-- Pas de saut dans ce jeu : hauteur de saut à 0 sur chaque personnage.
-- Avec un saut nul, le module de contrôle de Roblox cache aussi le bouton saut sur mobile
-- (et la barre espace ne fait plus rien).

local character = script:FindFirstAncestorWhichIsA("Model")
local humanoid = character and character:WaitForChild("Humanoid", 10) :: Humanoid?
if humanoid then
	humanoid.UseJumpPower = false
	humanoid.JumpHeight = 0
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
end

import { ethers } from "hardhat";

async function main() {
  const [sender, recipient] = await ethers.getSigners();

  const MockERC20 = await ethers.getContractFactory("MockERC20");
  const token = await MockERC20.deploy("Mock USDC", "mUSDC", 18);

  const MockYieldVault = await ethers.getContractFactory("MockYieldVault");
  const vault = await MockYieldVault.deploy(await token.getAddress());

  const Escrow = await ethers.getContractFactory("YieldStreamingEscrow");
  const escrow = await Escrow.deploy();

  const deposit = ethers.parseUnits("1000", 18);
  await token.mint(sender.address, deposit);
  await token.connect(sender).approve(await escrow.getAddress(), deposit);

  const now = (await ethers.provider.getBlock("latest"))!.timestamp;
  const start = now + 5;
  const end = start + 60;

  const tx = await escrow
    .connect(sender)
    .createStream(await vault.getAddress(), recipient.address, deposit, start, end, true);
  const receipt = await tx.wait();
  const created = receipt!.logs
    .map((l) => {
      try {
        return escrow.interface.parseLog(l as any);
      } catch {
        return null;
      }
    })
    .find((p) => p?.name === "StreamCreated");

  const streamId = created!.args.streamId as bigint;

  console.log("streamId", streamId.toString());
  console.log("sender", sender.address);
  console.log("recipient", recipient.address);

  // jump time forward a bit
  await ethers.provider.send("evm_setNextBlockTimestamp", [start + 20]);
  await ethers.provider.send("evm_mine", []);

  console.log("preview assets", (await escrow.previewClaimAssets(streamId)).toString());
  await (await escrow.connect(recipient).claim(streamId)).wait();
  console.log("recipient balance after claim", (await token.balanceOf(recipient.address)).toString());

  // simulate yield arriving to the vault
  await vault.simulateYield(ethers.parseUnits("500", 18));

  await ethers.provider.send("evm_setNextBlockTimestamp", [end + 1]);
  await ethers.provider.send("evm_mine", []);

  await (await escrow.connect(recipient).claim(streamId)).wait();
  console.log("recipient balance after final claim", (await token.balanceOf(recipient.address)).toString());
}

main().catch((e) => {
  console.error(e);
  process.exitCode = 1;
});
